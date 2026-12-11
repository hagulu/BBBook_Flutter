import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_notifier.dart';
import '../../auth/providers/auth_state.dart';
import '../../bookshelf/data/bookshelf_repository.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/models/book_status.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../data/home_widget_platform.dart';
import '../models/home_widget_snapshot.dart';
import '../services/home_widget_cover_exporter.dart';
import '../services/home_widget_snapshot_builder.dart';
import 'home_widget_opacity_provider.dart';
import 'home_widget_theme_provider.dart';

/// 홈 화면 위젯 내용을 최신으로 유지하는 발행기. 앱 루트([HomeWidgetCoordinator])가
/// 구독해 앱이 떠 있는 동안 살아 있다.
///
/// 다시 발행하는 때:
/// - 책장 목록이 바뀜(책 정보·독서 상태·쪽수 수정, 책 등록·삭제, 동기화, 가져오기 등 —
///   모두 `bookshelfSyncVersionProvider`를 올린다)
/// - 로그인·로그아웃·계정 변경(기록 소유자 변경)
/// - 앱이 백그라운드로 갈 때(홈 화면이 보이기 직전, 놓친 변경까지 한 번 더 반영)
final homeWidgetPublisherProvider = Provider<HomeWidgetPublisher>((ref) {
  final publisher = HomeWidgetPublisher(
    readAuth: () => ref.read(authNotifierProvider),
    repository: () => ref.read(bookshelfRepositoryProvider),
    readOpacity: () => ref.read(homeWidgetOpacityProvider),
    readTheme: () => ref.read(homeWidgetThemeProvider).value,
  );
  ref.listen(
    authNotifierProvider.select((auth) => (auth.status, auth.recordOwnerId)),
    (_, _) => publisher.restart(),
  );
  ref.listen(bookshelfSyncVersionProvider, (_, _) => publisher.schedule());
  // 설정에서 바탕 불투명도를 바꾸면 바로 반영한다.
  ref.listen(
    homeWidgetOpacityProvider,
    (_, _) => publisher.schedule(immediate: true),
  );
  ref.listen(
    homeWidgetThemeProvider,
    (_, _) => publisher.schedule(immediate: true),
  );
  final lifecycle = AppLifecycleListener(
    onHide: () => publisher.schedule(immediate: true),
  );
  ref.onDispose(() {
    lifecycle.dispose();
    publisher.dispose();
  });
  publisher.schedule(immediate: true);
  return publisher;
});

class HomeWidgetPublisher {
  HomeWidgetPublisher({
    required this._readAuth,
    required this._repository,
    required this._readOpacity,
    required this._readTheme,
  });

  /// 저장이 연달아 일어날 때(쪽수 연속 수정 등) 한 번만 발행하도록 기다리는 시간.
  static const _debounce = Duration(milliseconds: 800);

  final AuthState Function() _readAuth;
  final BookshelfRepository Function() _repository;
  final int Function() _readOpacity;
  final String Function() _readTheme;
  final _platform = HomeWidgetPlatform.instance;
  final _coverExporter = const HomeWidgetCoverExporter();

  Timer? _timer;
  Future<void>? _running;
  bool _rerun = false;
  bool _disposed = false;
  bool _unsupported = false;
  String? _lastPublished;

  /// 로그인·로그아웃·계정 변경마다 올린다. 이전 세대의 발행은 끝나더라도 저장하지
  /// 않는다 — 이전 사용자의 내용이 로그아웃 상태를 덮어쓰지 않게 한다.
  int _generation = 0;

  /// 발행을 시작할 때마다 올린다. 따로 도는 표지 내려받기(2단계)는 그사이 더 새
  /// 발행이 시작됐으면 결과를 버린다.
  int _sequence = 0;

  /// [signOutNow] 이후 계정 상태가 바뀔 때까지 true — 그사이 발행은 로그아웃 상태로 한다.
  bool _signingOut = false;

  void schedule({bool immediate = false}) {
    if (_disposed || _unsupported) return;
    _timer?.cancel();
    _timer = Timer(immediate ? Duration.zero : _debounce, _start);
  }

  /// 계정 상태가 바뀌었을 때. 진행 중인 발행(표지 내려받기 등)을 기다리지 않고
  /// 새 상태로 바로 발행한다.
  void restart() {
    if (_disposed || _unsupported) return;
    _timer?.cancel();
    _generation++;
    _rerun = false;
    _signingOut = false;
    _start(force: true);
  }

  /// 로그아웃을 시작할 때(계정 상태가 실제로 바뀌기 전) 부른다. 원격 로그아웃을
  /// 기다리는 사이 앱이 종료돼도 위젯에 이전 사용자의 책이 남지 않게 로그아웃
  /// 상태를 바로 저장하고, 계정 상태가 바뀔 때([restart])까지 책을 다시 발행하지
  /// 않는다.
  Future<void> signOutNow() async {
    if (_disposed || _unsupported) return;
    _signingOut = true;
    _timer?.cancel();
    _generation++;
    _rerun = false;
    final generation = _generation;
    try {
      await _save(const HomeWidgetSnapshot.signedOut(), generation);
    } catch (e) {
      developer.log('[홈 위젯 로그아웃 반영] result=FAIL reason=${e.runtimeType}');
    }
  }

  void _start({bool force = false}) {
    if (_running != null && !force) {
      _rerun = true;
      return;
    }
    final run = _publish(_generation);
    _running = run;
    run.whenComplete(() {
      if (_running != run) return;
      _running = null;
      if (_rerun && !_disposed) {
        _rerun = false;
        _start();
      }
    });
  }

  bool _isStale(int generation) => _disposed || generation != _generation;

  Future<void> _publish(int generation) async {
    final sequence = ++_sequence;
    bool stale() => _isStale(generation);
    final auth = _readAuth();
    // 인증 확인 중에는 이전에 발행한 내용을 그대로 둔다(로그아웃 상태였다면 이미
    // 로그아웃 상태로 발행돼 있다).
    if (auth.isAuthLoading) return;
    try {
      final sharedDirectory = await _platform.sharedDirectory();
      final owner = auth.recordOwnerId;
      if (_signingOut || !auth.canUseApp || owner == null) {
        // 로그아웃 상태를 먼저 저장해 이전 사용자의 책이 바로 사라지게 하고, 표지
        // 썸네일은 그다음에 지운다.
        await _save(const HomeWidgetSnapshot.signedOut(), generation);
        if (sharedDirectory != null && !_isStale(generation)) {
          await _coverExporter.export(
            directoryPath: sharedDirectory,
            books: const [],
            allowDownload: false,
            isCancelled: stale,
          );
        }
        return;
      }

      final books = [
        for (final book in await _repository().getReadingTab())
          if (book.status == BookStatus.reading) book,
      ];
      HomeWidgetSnapshot snapshotWith(Map<int, String> covers) =>
          HomeWidgetSnapshot.books(
            owner: '$owner',
            books: buildHomeWidgetBooks(books: books, coverFileNames: covers),
          );
      if (sharedDirectory == null) {
        await _save(snapshotWith(const {}), generation);
        return;
      }
      // 1단계: 이미 기기에 있는 표지만으로 바로 발행한다(쪽수·상태 변경이 표지
      // 내려받기를 기다리지 않게).
      final local = await _coverExporter.export(
        directoryPath: sharedDirectory,
        books: books,
        allowDownload: false,
        isCancelled: stale,
      );
      if (stale()) return;
      await _save(snapshotWith(local.fileNames), generation);
      if (!local.hasPending || stale()) return;
      // 2단계: 서버에서 받아야 하는 표지는 이 발행과 따로 받는다 — 오프라인에서
      // 내려받기를 기다리는 동안 다음 쪽수·완독 반영이 밀리지 않게 한다.
      unawaited(
        _downloadCovers(
          directoryPath: sharedDirectory,
          books: books,
          snapshotWith: snapshotWith,
          generation: generation,
          sequence: sequence,
        ),
      );
    } on MissingPluginException {
      // 위젯을 지원하지 않는 플랫폼(테스트 환경 포함).
      _unsupported = true;
    } catch (e) {
      developer.log('[홈 위젯 갱신] result=FAIL reason=${e.runtimeType}');
    }
  }

  /// 서버 표지를 받아 오면 한 번 더 발행한다. 그사이 더 새 발행이 시작됐거나 계정이
  /// 바뀌었으면 공유 폴더도 스냅샷도 건드리지 않는다(새 발행이 자기 표지를 다시 챙긴다).
  Future<void> _downloadCovers({
    required String directoryPath,
    required List<BookItem> books,
    required HomeWidgetSnapshot Function(Map<int, String>) snapshotWith,
    required int generation,
    required int sequence,
  }) async {
    bool superseded() => _isStale(generation) || sequence != _sequence;
    try {
      final downloaded = await _coverExporter.export(
        directoryPath: directoryPath,
        books: books,
        allowDownload: true,
        isCancelled: superseded,
      );
      if (superseded()) return;
      await _save(snapshotWith(downloaded.fileNames), generation);
    } catch (e) {
      developer.log('[홈 위젯 표지 갱신] result=FAIL reason=${e.runtimeType}');
    }
  }

  Future<void> _save(HomeWidgetSnapshot snapshot, int generation) async {
    if (_isStale(generation)) return;
    final json = snapshot.encode(opacity: _readOpacity(), theme: _readTheme());
    if (json == _lastPublished) return;
    await _platform.saveSnapshot(json);
    _lastPublished = json;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
