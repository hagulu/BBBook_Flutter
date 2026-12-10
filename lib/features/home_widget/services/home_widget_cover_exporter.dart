import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as path;

import '../../../core/storage/local_image_store.dart';
import '../../bookshelf/data/finished_cover_cache_manager.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/services/book_cover_image_store.dart';

/// 위젯이 읽을 수 있는 공유 폴더에 책 표지 썸네일을 만들어 둔다.
///
/// 위젯(특히 iOS 위젯 확장)은 앱 폴더나 네트워크 이미지를 직접 읽을 수 없어
/// 표지를 작은 JPEG로 줄여 공유 폴더에 복사한다. 원본(로컬 표지 사본 또는 서버
/// 표지 캐시)이 그대로면 이미 만든 파일을 다시 쓰고, 목록에서 빠진 책의 파일은
/// 지운다.
class HomeWidgetCoverExporter {
  const HomeWidgetCoverExporter();

  /// 위젯 표지 썸네일 폭(px). 위젯 표지는 최대 약 60dp 폭이라 3배 밀도에도 충분하다.
  static const _thumbnailWidth = 180;
  static const _filePrefix = 'cover_';
  static const _downloadTimeout = Duration(seconds: 10);

  /// 동시에 도는 작업끼리 임시 파일 이름이 겹치지 않게 붙이는 번호.
  static int _tempSeed = 0;

  /// [books]의 표지 썸네일을 [directoryPath]에 맞춰 두고 책 id → 파일 이름을
  /// 돌려준다. 표지가 없거나 준비하지 못한 책은 결과에 없다(위젯이 기본 표지를 그린다).
  ///
  /// [allowDownload]가 false면 네트워크를 쓰지 않는다 — 서버 표지는 캐시에 있을
  /// 때만 쓰고, 없으면 [HomeWidgetCoverExport.hasPending]으로 알린다. 목록에서 빠진
  /// 책의 썸네일 정리는 받을 표지가 남지 않았을 때만 한다.
  ///
  /// [isCancelled]가 true가 되면(계정 변경·더 새 발행) 공유 폴더에 더 쓰거나 지우지
  /// 않는다 — 이전 작업이 로그아웃 정리 뒤 표지를 되살리거나 새 목록의 썸네일을
  /// 지우지 않게 한다.
  Future<HomeWidgetCoverExport> export({
    required String directoryPath,
    required List<BookItem> books,
    required bool allowDownload,
    bool Function()? isCancelled,
  }) async {
    bool cancelled() => isCancelled?.call() ?? false;
    final directory = Directory(directoryPath);
    if (!await directory.exists()) await directory.create(recursive: true);

    final results = await Future.wait([
      for (final book in books)
        _exportOne(directory, book, allowDownload, cancelled),
    ]);
    final fileNames = <int, String>{};
    var hasPending = false;
    for (var i = 0; i < books.length; i++) {
      final result = results[i];
      if (result.fileName != null) {
        fileNames[books[i].userBookId] = result.fileName!;
      }
      if (result.pending) hasPending = true;
    }
    if (!hasPending && !cancelled()) {
      await _removeStale(
        directory,
        keep: fileNames.values.toSet(),
        cancelled: cancelled,
      );
    }
    return HomeWidgetCoverExport(fileNames: fileNames, hasPending: hasPending);
  }

  Future<({String? fileName, bool pending})> _exportOne(
    Directory directory,
    BookItem book,
    bool allowDownload,
    bool Function() cancelled,
  ) async {
    final url = book.coverImageUrl;
    final source = await _sourceFile(url, allowDownload: allowDownload);
    if (source == null) {
      // 서버 표지를 아직 받지 않았을 뿐이면 다음 단계에서 다시 시도한다.
      final pending =
          !allowDownload &&
          url != null &&
          url.isNotEmpty &&
          LocalImageStore.isRemote(url);
      return (fileName: null, pending: pending);
    }
    try {
      final stat = await source.stat();
      final key = _fnv1a(
        '${source.path}|${stat.size}|${stat.modified.millisecondsSinceEpoch}',
      );
      final name = '$_filePrefix${book.userBookId}_$key.jpg';
      final target = File(path.join(directory.path, name));
      if (await target.exists()) return (fileName: name, pending: false);
      if (cancelled()) return (fileName: null, pending: false);
      // 이 작업만의 임시 파일에 쓴 뒤, 취소되지 않았을 때만 최종 이름으로 옮긴다
      // (확인과 이동 사이에 await가 없다). 취소된 작업이 다른 작업이 이미 쓰는
      // 최종 파일을 지우거나, 로그아웃 정리 뒤 표지를 되살리지 않는다.
      final temp = '${target.path}.${_tempSeed++}.tmp';
      final ok = await Isolate.run(
        () => _writeThumbnail(source.path, temp, _thumbnailWidth),
      );
      final tempFile = File(temp);
      if (!ok || cancelled()) {
        if (tempFile.existsSync()) tempFile.deleteSync();
        return (fileName: null, pending: false);
      }
      tempFile.renameSync(target.path);
      return (fileName: name, pending: false);
    } catch (_) {
      developer.log('[위젯 표지 준비] result=FAIL reason=thumbnail_error');
      return (fileName: null, pending: false);
    }
  }

  /// 표지 원본 파일. 로컬 표지 사본이 우선이고, 서버 표지는 표지 캐시에서 찾고
  /// [allowDownload]일 때만 받아 온다(오프라인이면 실패하고 기본 표지로 남는다).
  Future<File?> _sourceFile(
    String? coverUrl, {
    required bool allowDownload,
  }) async {
    if (coverUrl == null || coverUrl.isEmpty) return null;
    try {
      if (!LocalImageStore.isRemote(coverUrl)) {
        final file = await bookCoverImageStore.resolve(coverUrl);
        return file != null && await file.exists() ? file : null;
      }
      final cache = FinishedCoverCacheManager.instance;
      if (!allowDownload) return (await cache.getFileFromCache(coverUrl))?.file;
      return await cache.getSingleFile(coverUrl).timeout(_downloadTimeout);
    } catch (_) {
      developer.log('[위젯 표지 준비] result=FAIL reason=source_unavailable');
      return null;
    }
  }

  Future<void> _removeStale(
    Directory directory, {
    required Set<String> keep,
    required bool Function() cancelled,
  }) async {
    try {
      await for (final entity in directory.list()) {
        if (entity is! File) continue;
        final name = path.basename(entity.path);
        if (!name.startsWith(_filePrefix) || keep.contains(name)) continue;
        // 지우는 도중 더 새 발행이 시작됐으면 그 발행이 쓸 표지를 건드리지 않고 멈춘다.
        if (cancelled()) return;
        if (name.endsWith('.tmp')) {
          // 다른 작업이 지금 쓰는 임시 파일일 수 있어, 오래 남은 것(중단된 작업)만 지운다.
          final age = DateTime.now().difference((await entity.stat()).modified);
          if (age < const Duration(minutes: 1)) continue;
        }
        await entity.delete();
      }
    } catch (_) {
      developer.log('[위젯 표지 정리] result=FAIL reason=local_file_error');
    }
  }

  /// 실행마다 같은 값이 나오는 짧은 해시(파일 이름용).
  static String _fnv1a(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }
}

/// 표지 썸네일 준비 결과.
class HomeWidgetCoverExport {
  const HomeWidgetCoverExport({
    required this.fileNames,
    required this.hasPending,
  });

  /// 책 id → 공유 폴더 안 썸네일 파일 이름.
  final Map<int, String> fileNames;

  /// 네트워크로 받아야 하는 표지가 남았는지([HomeWidgetCoverExporter.export]의
  /// `allowDownload: false`일 때만 true가 될 수 있다).
  final bool hasPending;
}

/// isolate에서 원본을 [width] 폭으로 줄여 JPEG로 쓴다(원본이 더 작으면 그대로 폭 유지).
bool _writeThumbnail(String sourcePath, String targetPath, int width) {
  final bytes = File(sourcePath).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return false;
  final oriented = img.bakeOrientation(decoded);
  final resized = oriented.width > width
      ? img.copyResize(oriented, width: width)
      : oriented;
  File(targetPath).writeAsBytesSync(img.encodeJpg(resized, quality: 85));
  return true;
}
