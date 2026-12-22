import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_image_store.dart';
import '../../book_detail/data/book_detail_api.dart';
import '../../book_record/data/book_record_api.dart';
import '../../book_search/data/book_search_api.dart';
import '../models/book_category.dart';
import '../models/book_item.dart';
import '../models/book_status.dart';
import '../models/book_tag.dart';
import '../models/shelf_filter.dart';
import '../models/record_patch.dart';
import 'book_category_dao.dart';
import '../../book_note/services/note_memo_image_store.dart';
import '../../book_reflection/services/reflection_image_store.dart';
import '../../storage_mode/data/storage_mode_store.dart';
import '../services/book_cover_image_store.dart';
import 'bookshelf_api.dart';
import 'bookshelf_dao.dart';
import 'bookshelf_database.dart';

/// 책장 기능의 source of truth. 화면은 항상 이 레포지토리를 통해 로컬 DB만
/// 읽고, [sync]를 호출했을 때만 서버와 통신한다.
class BookshelfRepository {
  BookshelfRepository({
    required this._api,
    required this._recordApi,
    required this._bookDetailApi,
    required this._bookSearchApi,
    this._dao = const BookshelfDao(),
    this._categoryDao = const BookCategoryDao(),
    this._uuid = const Uuid(),
    StorageModeStore? storageMode,
  }) : _storageMode = storageMode ?? storageModeStore;

  final BookshelfApi _api;
  final BookRecordApi _recordApi;
  final BookDetailApi _bookDetailApi;
  final BookSearchApi _bookSearchApi;
  final BookshelfDao _dao;
  final BookCategoryDao _categoryDao;
  final Uuid _uuid;
  final StorageModeStore _storageMode;

  /// [pushDirtyRecord] 호출을 책별로 순서대로 실행시키는 체인. 겹치는 호출이
  /// 동시에 같은 baseline으로 push를 보내면 서버가 뒤에 도착한 요청을 (실제
  /// 충돌이 아닌데도) 409로 거부해 그 로컬 편집을 잃을 수 있다 — 자세한
  /// 내용은 [pushDirtyRecord] 참고.
  final Map<int, Future<void>> _dirtyPushChains = {};
  Future<bool>? _syncInFlight;

  /// 새 요청을 시작하지 않고 이미 실행 중인 동기화만 기다린다.
  Future<void> waitForCurrentSync() async {
    final pending = _syncInFlight;
    if (pending != null) await pending;
  }

  /// 서버에서 받을 수 없다고 확인된(404 등) 업로드 표지 URL. 재시도해도
  /// 같으므로 누락 수에서 뺀다.
  final Set<String> _unavailableCoverUrls = {};

  /// 사용자가 직접 올린 표지인지. 업로드 표지는 서버 저장 경로
  /// `{prefix}/user-books/{userBookId}/thumbnail/…`에 있다(attachments API
  /// 문서). 로컬 저장 모드 전환에서 사본을 표지 원본으로 승격하는 대상은
  /// 이 표지뿐이다 — 알라딘 등 공용 표지는 서버 기록 정리와 무관하므로 URL을
  /// 원본으로 두고, 사본은 [storeShelfCovers]가 평소에 저장해 둔다.
  static bool _isUploadedCover(String url) {
    final path = Uri.tryParse(url)?.path ?? '';
    return path.contains('/user-books/') && path.contains('/thumbnail/');
  }

  /// 아직 이 기기에 사본이 없는 업로드 표지(파일이 사라진 사본 포함).
  ///
  /// [includeUnavailable]이 false면 이전 시도에서 서버가 주지 않는다고
  /// 확인된 표지는 뺀다(다시 받아도 같으므로).
  Future<List<({int userBookId, String coverImageUrl})>>
  _uploadedCoversPendingDownload({bool includeUnavailable = false}) async {
    final pending = <({int userBookId, String coverImageUrl})>[];
    for (final cover in await _dao.getRemoteCoversWithLocalCopy()) {
      if (!_isUploadedCover(cover.coverImageUrl)) continue;
      if (!includeUnavailable &&
          _unavailableCoverUrls.contains(cover.coverImageUrl)) {
        continue;
      }
      // resolve()는 경로만 만든다 — 파일이 지워졌거나 비어 있으면 다시 받는다.
      final copy = await bookCoverImageStore.resolve(cover.localCoverPath);
      if (copy != null && await copy.exists() && await copy.length() > 0) {
        continue;
      }
      pending.add((
        userBookId: cover.userBookId,
        coverImageUrl: cover.coverImageUrl,
      ));
    }
    return pending;
  }

  /// 사용자가 올린 서버 표지 중 이 기기에 사본이 없는 것을 모두 내려받아
  /// 연결한다. 로컬 저장 모드 전환([LocalStorageMigrationService]) 전용이다
  /// — 서버 기록 정리 뒤에는 표지 파일도 서버에서 지워진다.
  Future<LocalImageSyncReport> downloadUploadedCovers({
    void Function(int done, int total)? onProgress,
  }) async {
    // 뒤에서 도는 책장 표지 저장과 같은 파일을 동시에 받지 않게 기다린다.
    await _coverStoreInFlight;
    final expectedGeneration = BookshelfDatabase.sessionGeneration;
    final pending = await _uploadedCoversPendingDownload();
    // 이전 시도에서 이미 받을 수 없다고 확인돼 이번에는 요청하지 않는 표지도
    // 확보하지 못한 이미지이므로 결과 건수에 포함한다.
    final previouslyUnavailable =
        (await _uploadedCoversPendingDownload(
          includeUnavailable: true,
        )).length -
        pending.length;
    var stored = 0;
    var unavailable = previouslyUnavailable;
    var failed = 0;
    var done = 0;
    onProgress?.call(0, pending.length);
    for (final cover in pending) {
      if (BookshelfDatabase.sessionGeneration != expectedGeneration) break;
      final result = await bookCoverImageStore.ensureDownloaded(
        cover.coverImageUrl,
      );
      switch (result.status) {
        case LocalImageDownloadStatus.failed:
          failed++;
        case LocalImageDownloadStatus.unavailable:
          unavailable++;
          _unavailableCoverUrls.add(cover.coverImageUrl);
        case LocalImageDownloadStatus.stored:
          if (BookshelfDatabase.sessionGeneration != expectedGeneration) break;
          await _dao.setLocalCoverCopy(
            userBookId: cover.userBookId,
            coverImageUrl: cover.coverImageUrl,
            localCoverPath: result.localImagePath!,
          );
          stored++;
      }
      onProgress?.call(++done, pending.length);
    }
    if (stored > 0 || failed > 0 || unavailable > 0) {
      developer.log(
        '[책 표지 로컬 저장] stored=$stored unavailable=$unavailable '
        'failed=$failed',
      );
    }
    return LocalImageSyncReport(
      stored: stored,
      unavailable: unavailable,
      failed: failed,
    );
  }

  /// 아직 사본을 확보하지 못한 업로드 표지 수(다시 시도하면 받을 수 있는
  /// 것만).
  Future<int> countUploadedCoversPendingDownload() async =>
      (await _uploadedCoversPendingDownload()).length;

  /// 로컬 저장 모드 전환 직후 짝지어 둔 표지 사본을 표지 원본으로 삼는다
  /// ([BookshelfDao.promoteLocalCoverCopies]).
  Future<void> promoteLocalCoverCopies() => _dao.promoteLocalCoverCopies();

  /// 서버 동기화. dirty 로컬 행(책 기록 화면에서 로컬 우선 반영한 뒤 아직
  /// 서버에 반영되지 못한 수정)이 있으면 먼저 일괄 push한 뒤, 로컬에 동기화
  /// 기준값(마지막 since)이 없으면(최초 로그인 또는 로그아웃 후 최초 구성)
  /// 전체 동기화를, 있으면 증분 동기화를 수행한다. 증분 응답이
  /// fullSyncRequired를 반환하면(삭제 이력 유실 가능) 전체 동기화로 대체한다.
  ///
  /// 반환값은 실제로 로컬 DB가 바뀌었는지 여부. 변경이 없으면 호출 측이
  /// 탭 목록 provider들을 불필요하게 무효화하지 않도록 하기 위함이다.
  ///
  /// 요청 시작 시점의 [BookshelfDatabase.sessionGeneration]을 기억해 두고,
  /// 응답을 받은 뒤 값이 바뀌었으면(그 사이 로그아웃 등으로 [clearLocal]이
  /// 실행됨) 결과를 로컬 DB에 쓰지 않고 버린다. 그러지 않으면 이전 세션의
  /// 응답이 clear 이후 되살아나 다음 로그인 사용자에게 노출될 수 있다.
  ///
  /// 동기화가 끝나면(성공·실패·로컬 저장 모드 무관) 책장 표지 저장
  /// ([storeShelfCovers])을 뒤에서 이어 실행한다.
  Future<bool> sync({bool retryDeferred = false}) =>
      _syncInFlight ??= _runSync(retryDeferred: retryDeferred).whenComplete(() {
        _syncInFlight = null;
        unawaited(storeShelfCovers());
      });

  Future<void>? _coverStoreInFlight;
  bool _coverStoreRerun = false;

  /// 연속으로 이만큼 일시적 실패가 나면 오프라인으로 보고 이번 회차를
  /// 멈춘다(다음 동기화 때 다시 시도).
  static const _coverStoreMaxConsecutiveFailures = 3;

  /// 책장에 있는 모든 책의 서버 표지(검색 API 썸네일·사용자 업로드 표지)를
  /// 기기에 저장한다.
  ///
  /// **표지 저장 정책** — 캐시가 아니라 보관이다. 책이 책장에 남아 있는 한
  /// 표지 파일을 앱 지원 디렉터리(`book_covers/`, OS가 임의로 비우지
  /// 않는다)에 두고, 화면은 항상 그 파일을 먼저 보여준다
  /// ([BookshelfDao] `_rowToBookItem`) — 지하철처럼 네트워크가 없어도
  /// 표지가 보이게 하기 위함이다. 만료·개수 제한은 없고, 책이 책장에서
  /// 빠지거나 표지가 바뀌어 더 이상 어떤 책도 참조하지 않을 때만 지운다
  /// (마지막 단계의 [LocalImageStore.pruneOrphans]).
  ///
  /// 진행 중에 다시 불리면 끝난 뒤 한 번 더 돈다(그 사이 추가된 책 반영).
  Future<void> storeShelfCovers() {
    final running = _coverStoreInFlight;
    if (running != null) {
      _coverStoreRerun = true;
      return running;
    }
    return _coverStoreInFlight = _storeShelfCoversLoop().whenComplete(
      () => _coverStoreInFlight = null,
    );
  }

  Future<void> _storeShelfCoversLoop() async {
    do {
      _coverStoreRerun = false;
      try {
        await _storeShelfCoversOnce();
      } catch (_) {
        developer.log('[책장 표지 저장] result=FAIL reason=unexpected_error');
      }
    } while (_coverStoreRerun);
  }

  Future<void> _storeShelfCoversOnce() async {
    final expectedGeneration = BookshelfDatabase.sessionGeneration;
    var stored = 0;
    var failed = 0;
    var consecutiveFailures = 0;
    for (final cover in await _dao.getRemoteCoversWithLocalCopy()) {
      if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;
      if (_unavailableCoverUrls.contains(cover.coverImageUrl)) continue;
      final copy = await bookCoverImageStore.resolve(cover.localCoverPath);
      if (copy != null && await copy.exists() && await copy.length() > 0) {
        continue;
      }
      final result = await bookCoverImageStore.ensureDownloaded(
        cover.coverImageUrl,
        // 업로드 표지는 기존 사본 이름(경로 기준)과 맞춘다.
        distinguishQuery: !_isUploadedCover(cover.coverImageUrl),
      );
      switch (result.status) {
        case LocalImageDownloadStatus.stored:
          consecutiveFailures = 0;
          if (BookshelfDatabase.sessionGeneration != expectedGeneration) {
            return;
          }
          await _dao.setLocalCoverCopy(
            userBookId: cover.userBookId,
            coverImageUrl: cover.coverImageUrl,
            localCoverPath: result.localImagePath!,
          );
          stored++;
        case LocalImageDownloadStatus.unavailable:
          consecutiveFailures = 0;
          _unavailableCoverUrls.add(cover.coverImageUrl);
        case LocalImageDownloadStatus.failed:
          failed++;
          consecutiveFailures++;
      }
      if (consecutiveFailures >= _coverStoreMaxConsecutiveFailures) break;
    }
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;
    final removed = await bookCoverImageStore.pruneOrphans(
      await _dao.getReferencedCoverPaths(),
    );
    if (stored > 0 || failed > 0 || removed > 0) {
      developer.log(
        '[책장 표지 저장] stored=$stored failed=$failed removed=$removed',
      );
    }
  }

  /// 표지 파일을 지우되, 다른 책이 아직 같은 파일을 참조하면 남긴다(같은
  /// 서버 표지 URL은 한 파일을 공유한다). [except]는
  /// [LocalImageStore.delete]와 같다.
  Future<void> deleteCoverFileIfUnused(String? stored, {String? except}) async {
    final name = bookCoverImageStore.fileNameOf(stored);
    if (name == null) return;
    final referenced = await _dao.getReferencedCoverPaths();
    if (referenced.map(bookCoverImageStore.fileNameOf).contains(name)) return;
    await bookCoverImageStore.delete(stored, except: except);
  }

  Future<bool> _runSync({required bool retryDeferred}) async {
    // 로컬 저장 모드에서는 로컬이 원본이다 — 올리지도, 서버 변경을 받지도
    // 않는다(서버 기록은 이전 완료 시점에 소프트 삭제됐다).
    if (await _storageMode.isLocal()) return false;
    final expectedGeneration = BookshelfDatabase.sessionGeneration;

    if (retryDeferred) await _dao.resetRetryDelays();
    await _pushDirtyRecords(expectedGeneration);
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) {
      return false;
    }

    final since = await _dao.getLastSyncedAt();
    if (since == null) {
      return _fullSync(expectedGeneration);
    }

    final result = await _api.getSyncChanges(since: since);
    if (result.fullSyncRequired) {
      // 증분 응답의 syncedAt(서버 시각)을 기준값으로 쓴다. 클라이언트
      // now()를 쓰면 기기 시계가 서버보다 앞서 있을 때 그 오차만큼 이후
      // 서버 변경을 영구히 놓칠 수 있다.
      return _fullSync(expectedGeneration, baseline: result.syncedAt);
    }

    if (BookshelfDatabase.sessionGeneration != expectedGeneration) {
      return false;
    }

    // 변경이 없어도 매번 반영한다: 기준값(since)을 항상 앞으로 당겨야
    // 다음 증분 요청이 갈수록 넓어지는 구간을 다시 스캔하지 않는다.
    await _dao.applyChanges(
      upserted: result.upserted,
      deletedUserBookIds: result.deletedUserBookIds,
      syncedAt: result.syncedAt,
    );
    return result.upserted.isNotEmpty || result.deletedUserBookIds.isNotEmpty;
  }

  /// [baseline]을 넘기지 않으면(최초 동기화 등 서버 시각을 알 수 없을 때)
  /// 요청 직전 클라이언트 시각(UTC)을 기준값으로 쓴다.
  Future<bool> _fullSync(int expectedGeneration, {DateTime? baseline}) async {
    final requestedAt = baseline ?? DateTime.now().toUtc();
    final serverItems = await _api.getSync();
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) {
      return false;
    }
    await _dao.reconcile(serverItems, requestedAt);
    return true;
  }

  /// 이미 받아 둔 `/api/me/records` 응답의 `books`(`/api/me/books/sync`와
  /// 같은 필드)로 책장 테이블을 맞춘다. 서버 → 로컬 전환 전용 용도는
  /// `BookNoteRepository.applyFullRecords`와 같다.
  Future<bool> applyFullRecords(
    List<BookItem> books, {
    required int expectedGeneration,
    required DateTime baseline,
  }) async {
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) {
      return false;
    }
    await _dao.reconcile(books, baseline);
    return true;
  }

  /// dirty 표시된 책 기록 로컬 수정을 서버로 일괄 재전송한다(오프라인/실패로
  /// 아직 반영되지 못한 것들 — 책 기록 화면에서 편집 직후 시도하는
  /// [pushDirtyRecord]와 같은 책별 큐를 공유한다). 그러지 않고 이 행들을
  /// 직접 push하면, 마침 그 책을 편집 중이던 화면의 즉시 push와 여기서의
  /// push가 동시에 나가 서로의 결과를 덮어쓸 수 있다(연속 편집 유실과
  /// 동일한 경합 — [pushDirtyRecord] 참고).
  ///
  /// 각 행은 독립적으로 처리한다 — 한 행이 실패해도(네트워크 오류 등) 다른
  /// 행들의 push는 계속 시도하고, dirty가 남은 행은 다음 동기화 때 다시
  /// 재시도된다.
  Future<void> _pushDirtyRecords(int expectedGeneration) async {
    final dirty = await _dao.getDirtyRecords();
    for (final record in dirty) {
      if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;
      await pushDirtyRecord(record.item.userBookId);
    }
  }

  /// 특정 책의 dirty 로컬 편집을 서버로 push한다. 책 기록 화면의 편집 직후
  /// 즉시 호출([BookRecordRepository.updateRecord])되기도 하고, 동기화
  /// 시점([_pushDirtyRecords])에도 호출된다 — 두 경로가 겹쳐도(연속 편집
  /// 도중 앱이 포그라운드로 전환돼 동기화가 도는 등) 안전하도록 같은 책에
  /// 대한 모든 호출을 [_dirtyPushChains]로 한 줄로 세운다. 그러지 않으면
  /// 두 요청이 같은 `synced_updated_at` 기준값으로 동시에 나가고, 서버에
  /// 먼저 도착한 요청만 성공하며 나중 요청은 (실제로는 우리 자신의 앞선
  /// 요청 때문에 바뀐) 최신 updated_at과 비교돼 진짜 충돌이 아닌데도 409로
  /// 거부된다 — 그 결과가 [BookshelfDao.resolveConflict]로 이어지면 방금
  /// 성공한 편집까지 서버 상태로 되돌아갈 수 있다.
  ///
  /// 매 호출마다 실행 시점의 최신 dirty 행을 다시 읽는다(호출 시점의
  /// 스냅샷을 들고 있지 않음) — 그래야 대기 중이던 호출이 실제로 실행될
  /// 때 그 사이 쌓인 편집까지 포함해서 보낸다. dirty가 아니면(이미 push가
  /// 끝났으면) 아무 것도 하지 않는다.
  Future<void> pushDirtyRecord(
    int userBookId, {
    bool reportPermanentCreateFailure = false,
  }) {
    final previous = _dirtyPushChains[userBookId] ?? Future<void>.value();
    final generation = BookshelfDatabase.sessionGeneration;
    final operation = previous.then(
      (_) => generation != BookshelfDatabase.sessionGeneration
          ? Future<void>.value()
          : _pushOneDirtyRecord(
              userBookId,
              reportPermanentCreateFailure: reportPermanentCreateFailure,
            ),
    );
    // 호출부에 영구 CREATE 오류를 전달하더라도 내부 큐는 성공 Future로
    // 이어서 다음 dirty push가 건너뛰어지지 않게 한다.
    _dirtyPushChains[userBookId] = operation.catchError((_, _) {});
    return operation;
  }

  /// [userBookId]에 대한 서버 쓰기를 [pushDirtyRecord]와 같은 책별 순서
  /// 큐([_dirtyPushChains])에 태워 실행한다. dirty push를 거치지 않고 직접
  /// 서버 API를 호출하는 다른 쓰기(예:
  /// [BookRecordRepository.updateSourceType]의 book-info 조합 저장)가 이
  /// 책의 dirty push와 동시에 나가 서로의 `updated_at` 기준값을 무효화시키는
  /// 것을 막기 위해 쓴다 — [pushDirtyRecord] 문서의 경합 설명과 동일한
  /// 이유다.
  ///
  /// [action] 실행 중 던진 예외는 이 메서드가 반환한 Future로 그대로
  /// 전달된다(호출부가 처리) — 그와 별개로 큐 자체는 항상 다음 대기 항목이
  /// 이어지도록 에러를 내부적으로도 삼킨다.
  Future<T> runSerializedForBook<T>(
    int userBookId,
    Future<T> Function() action,
  ) {
    final previous = _dirtyPushChains[userBookId] ?? Future<void>.value();
    final generation = BookshelfDatabase.sessionGeneration;
    final operation = previous.then((_) {
      if (generation != BookshelfDatabase.sessionGeneration) {
        throw const ApiException('로그인 상태가 변경되었습니다.');
      }
      return action();
    });
    _dirtyPushChains[userBookId] = operation.then((_) {}).catchError((_, _) {});
    return operation;
  }

  /// 실행 시점(대기열에서 순서가 왔을 때)의 최신 세션 generation과 dirty
  /// 상태를 기준으로 한다 — 큐에 오래 대기했을 수 있어 호출 시점 값을
  /// 넘겨받지 않고 여기서 새로 읽는다.
  Future<void> _pushOneDirtyRecord(
    int userBookId, {
    required bool reportPermanentCreateFailure,
  }) async {
    // 로컬 저장 모드에서는 dirty 행을 그대로 로컬에 남겨 둔다(서버로 올리지
    // 않는 것이 정상 상태다).
    if (await _storageMode.isLocal()) return;
    final expectedGeneration = BookshelfDatabase.sessionGeneration;
    final dirty = await _dao.getDirtyRecord(userBookId);
    if (dirty == null) return;
    if (!await _dao.canRetryPush(userBookId)) return;
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;
    final pending = await _dao.pendingOperation(userBookId);
    if (pending.deleted) {
      await _pushDeletedBook(
        dirty.item,
        expectedGeneration,
        createAttempted: pending.createAttempted,
      );
      return;
    }
    await _pushDirtyItem(
      dirty,
      expectedGeneration,
      reportPermanentCreateFailure: reportPermanentCreateFailure,
    );
  }

  /// dirty 행 한 건을 서버로 push한다. 요청 body는 이 행에 쌓인 로컬 편집이
  /// 실제로 건드린 필드([DirtyRecord.changedFields])만으로 만든다
  /// ([RecordPatch.fromSnapshot]) — 건드리지 않은 필드는 키 자체가 빠져
  /// 서버 값이 유지되고, 사용자가 지운 필드는 명시적 `null`로 나가 실제로
  /// 삭제된다(api-doc의 PATCH 필드 처리 규칙).
  ///
  /// 성공하면 이 push를 보낸 뒤로 로컬 행이 더 바뀌지 않았을 때만(요청을
  /// 만들 때 읽은 [BookItem.updatedAt]과 현재 로컬 값이 같을 때만) 응답으로
  /// 확정 반영하고 dirty를 해제한다. 그 사이 새 로컬 편집이 쌓였으면(이
  /// 네트워크 요청이 오가는 동안 사용자가 같은 책을 또 편집하는 경우 — 같은
  /// 책에 대한 push 자체는 [pushDirtyRecord]의 큐로 직렬화되지만, 로컬 편집
  /// 자체는 그 큐를 기다리지 않고 즉시 반영되므로 이 창구는 여전히 남는다)
  /// 그 편집을 덮어쓰면 안 되므로 필드는 그대로 두고 충돌 검사 기준값만
  /// 이번 응답의 서버 updated_at으로 갱신한다 — dirty는 남아 다음 push가
  /// 최신 상태를 다시 보낸다. 그 확인과 쓰기는 [BookshelfDao.confirmPush]가
  /// 한 트랜잭션에서 처리한다(여기서 먼저 읽고 뒤이어 쓰면 그 사이에 새
  /// 편집이 끼어들 수 있다). 409로 거부된 경우도 같은 이유로
  /// [BookshelfDao.resolveConflict]에 같은 기준값을 넘긴다.
  Future<void> _pushDirtyItem(
    DirtyRecord record,
    int expectedGeneration, {
    required bool reportPermanentCreateFailure,
  }) async {
    final item = record.item;
    try {
      if (item.serverId == null) {
        await _createDirtyItem(item, expectedGeneration);
        if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;
        final next = await _dao.getDirtyRecord(item.userBookId);
        if (next?.item.serverId != null) {
          await _pushOneDirtyRecord(
            item.userBookId,
            reportPermanentCreateFailure: reportPermanentCreateFailure,
          );
        }
        return;
      }
      if (record.changedFields?.contains(bookInfoDirtyField) ?? false) {
        await _pushBookInfo(record, expectedGeneration);
        return;
      }
      final data = await _recordApi.patchRecord(
        userBookId: item.serverId!,
        patch: RecordPatch.fromSnapshot(
          item,
          changedFields: record.changedFields,
        ),
        updatedAt: record.baseUpdatedAt,
      );
      if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;

      final serverItem = BookItem.fromDetailJson(
        data,
        createdAt: item.createdAt,
        localUserBookId: item.userBookId,
        clientRequestId: item.clientRequestId,
        createThumbnailPath: item.createThumbnailPath,
      );
      final applied = await _dao.confirmPush(
        serverItem,
        capturedUpdatedAt: item.updatedAt,
      );
      developer.log(
        '[책 기록 더티 push] userBookId=${item.userBookId} result=SUCCESS '
        'applied=$applied',
      );
    } on ApiException catch (e) {
      if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;
      if (item.serverId == null && _isPermanentCreateFailure(e)) {
        if (reportPermanentCreateFailure) {
          await _dao.deleteOne(item.userBookId);
          await _deleteManagedPendingThumbnail(item.createThumbnailPath);
        }
        developer.log(
          '[책 CREATE 더티 push] localUserBookId=${item.userBookId} '
          'result=FAIL reason=permanent_api_error status=${e.statusCode}',
        );
        if (reportPermanentCreateFailure) rethrow;
        await _dao.deferPush(
          item.userBookId,
          capturedUpdatedAt: item.updatedAt,
          reason: 'create_rejected_${e.statusCode}',
        );
      } else if (e.statusCode == 409 && item.serverId != null) {
        if (record.changedFields?.contains(bookInfoDirtyField) ?? false) {
          await _dao.updatePushBaseline(item.userBookId, null);
          await _dao.deferPush(
            item.userBookId,
            capturedUpdatedAt: item.updatedAt,
            reason: 'conflict',
          );
          developer.log(
            '[책 정보 동기화] userBookId=${item.userBookId} result=FAIL reason=conflict_retry_pending',
          );
          return;
        }
        if (await _retryNewerLocalEdit(record, expectedGeneration)) return;
        final reverted = await _dao.resolveConflict(
          item.userBookId,
          capturedUpdatedAt: item.updatedAt,
        );
        developer.log(
          '[책 기록 더티 push] userBookId=${item.userBookId} '
          'result=FAIL reason=conflict reverted=$reverted',
        );
      } else {
        if (e.statusCode == 400 || e.statusCode == 404) {
          await _dao.deferPush(
            item.userBookId,
            capturedUpdatedAt: item.updatedAt,
            reason: 'record_rejected_${e.statusCode}',
          );
        }
        developer.log(
          '[책 기록 더티 push] userBookId=${item.userBookId} result=FAIL reason=${e.statusCode ?? "network"}',
        );
      }
    } catch (e) {
      developer.log(
        '[책 기록 더티 push] userBookId=${item.userBookId} result=FAIL reason=unknown',
      );
    }
  }

  /// 기록 PATCH의 409는 "이 기기가 마지막으로 본 뒤 서버 행이 바뀌었다"는
  /// 뜻일 뿐, 어느 쪽 편집이 나중인지는 알려주지 않는다. 그대로 서버 값을
  /// 따르면 다른 기기보다 나중에 한 이 기기의 편집(예: 오프라인 수정 뒤 재연결)도
  /// 안내 없이 사라진다. 그래서 서버의 현재 `updated_at`을 다시 읽어 이 기기의
  /// 편집([BookItem.updatedAt])이 더 나중이면 그 값을 기준으로 한 번 더
  /// 보낸다 — 이 기기가 바꾼 필드만 담는 부분 PATCH라 다른 곳에서 바뀐 나머지
  /// 필드는 그대로 남는다. 서버 쪽이 나중이면 false를 돌려 기존처럼 서버 값을
  /// 따른다([BookshelfDao.resolveConflict]).
  ///
  /// 서버 시각을 확인하지 못하면 어느 쪽이 나중인지 모르므로 편집을 버리지
  /// 않고 dirty로 남긴 채(true) 다음 동기화가 같은 판단을 다시 하게 한다.
  /// 서버에 책이 없다는 404만 기존 충돌 처리(서버 기준 재조회)로 넘긴다.
  /// 확인·재전송 요청의 실패는 예외로 던지지 않는다.
  Future<bool> _retryNewerLocalEdit(
    DirtyRecord record,
    int expectedGeneration,
  ) async {
    final item = record.item;
    final DateTime serverUpdatedAt;
    try {
      serverUpdatedAt = await _recordApi.getRecordUpdatedAt(item.serverId!);
    } catch (e) {
      if (BookshelfDatabase.sessionGeneration != expectedGeneration) {
        return true;
      }
      final status = e is ApiException ? e.statusCode : null;
      if (status == 404) return false;
      // 일시 오류(응답 없음·429·5xx)는 다음 동기화가 바로 다시 판단하고,
      // 그 밖의 거부는 재시도 간격만 늘려 같은 요청이 반복되지 않게 한다.
      if (status != null && status != 429 && status < 500) {
        await _dao.deferPush(
          item.userBookId,
          capturedUpdatedAt: item.updatedAt,
          reason: 'conflict_check_$status',
        );
      }
      developer.log(
        '[책 기록 충돌 확인] userBookId=${item.userBookId} '
        'result=FAIL reason=${status ?? "network"} keep=dirty',
      );
      return true;
    }
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) return true;
    if (!item.updatedAt.isAfter(serverUpdatedAt)) return false;

    try {
      final data = await _recordApi.patchRecord(
        userBookId: item.serverId!,
        patch: RecordPatch.fromSnapshot(
          item,
          changedFields: record.changedFields,
        ),
        updatedAt: serverUpdatedAt,
      );
      if (BookshelfDatabase.sessionGeneration != expectedGeneration) {
        return true;
      }
      final serverItem = BookItem.fromDetailJson(
        data,
        createdAt: item.createdAt,
        localUserBookId: item.userBookId,
        clientRequestId: item.clientRequestId,
        createThumbnailPath: item.createThumbnailPath,
      );
      final applied = await _dao.confirmPush(
        serverItem,
        capturedUpdatedAt: item.updatedAt,
      );
      developer.log(
        '[책 기록 더티 push] userBookId=${item.userBookId} result=SUCCESS '
        'reason=conflict_local_newer applied=$applied',
      );
    } on ApiException catch (e) {
      // 다시 409면(확인하는 사이 또 바뀜) dirty를 남겨 다음 동기화가 같은
      // 판단을 반복한다.
      if (BookshelfDatabase.sessionGeneration == expectedGeneration &&
          (e.statusCode == 400 || e.statusCode == 404)) {
        await _dao.deferPush(
          item.userBookId,
          capturedUpdatedAt: item.updatedAt,
          reason: 'record_rejected_${e.statusCode}',
        );
      }
      developer.log(
        '[책 기록 더티 push] userBookId=${item.userBookId} result=FAIL '
        'reason=conflict_retry_${e.statusCode ?? "network"} keep=dirty',
      );
    } catch (_) {
      developer.log(
        '[책 기록 더티 push] userBookId=${item.userBookId} result=FAIL '
        'reason=conflict_retry_unknown keep=dirty',
      );
    }
    return true;
  }

  bool _isPermanentCreateFailure(ApiException error) =>
      error.statusCode == 400 ||
      error.statusCode == 404 ||
      error.statusCode == 409;

  /// server_id가 없는 dirty 로컬 책만 CREATE한다. clientRequestId가 없는
  /// 기존 호환 행은 새 UUID를 push 시점에 만들어서는 안 되므로 그대로
  /// 실패 상태를 유지한다.
  Future<void> _createDirtyItem(BookItem item, int expectedGeneration) async {
    final clientRequestId = item.clientRequestId;
    if (clientRequestId == null) {
      throw StateError('Pending user_book has no clientRequestId');
    }
    if (item.isbn13 != null &&
        !(await _dao.pendingOperation(item.userBookId)).deleted) {
      for (final id in await _dao.pendingDeletesForIsbn(item.isbn13!)) {
        await pushDirtyRecord(id);
      }
      if ((await _dao.pendingDeletesForIsbn(item.isbn13!)).isNotEmpty) {
        if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;
        await _dao.deferPush(
          item.userBookId,
          capturedUpdatedAt: item.updatedAt,
          reason: 'predecessor_delete_pending',
        );
        throw const ApiException('이전 책 삭제를 서버에 반영한 뒤 재시도합니다.');
      }
    }
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;
    if (!await _dao.markCreateAttempted(item.userBookId)) return;
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;

    final response = item.isbn13 == null
        ? await _bookSearchApi.postCustomBook(
            title: item.title,
            author: item.author,
            publisher: item.publisher,
            statsTotalPages: item.statsTotalPages,
            categoryId: item.displayCategoryId,
            thumbnailFile: item.createThumbnailPath == null
                ? null
                : File(item.createThumbnailPath!),
            status: item.status.apiValue,
            clientRequestId: clientRequestId,
            sourceType: item.sourceType,
            wantToReread: item.wantToReread,
            myRating: item.myRating,
            shortReview: item.shortReview,
            difficulty: item.difficulty,
            finishedAt: _formatDate(item.finishedAt),
          )
        : await _bookDetailApi.addToBookshelf(
            isbn13: item.isbn13!,
            status: item.status.apiValue,
            clientRequestId: clientRequestId,
            sourceType: item.sourceType,
            wantToReread: item.wantToReread,
            myRating: item.myRating,
            shortReview: item.shortReview,
            difficulty: item.difficulty,
            finishedAt: _formatDate(item.finishedAt),
          );
    if (BookshelfDatabase.sessionGeneration != expectedGeneration) return;

    await _dao.confirmCreate(
      localId: item.userBookId,
      capturedUpdatedAt: item.updatedAt,
      response: response,
    );
    await _deleteManagedPendingThumbnail(item.createThumbnailPath);
    developer.log(
      '[책 CREATE 더티 push] localUserBookId=${item.userBookId} '
      'serverUserBookId=${response.userBookId} result=SUCCESS '
      'created=${response.created}',
    );
  }

  Future<void> _pushDeletedBook(
    BookItem item,
    int generation, {
    required bool createAttempted,
  }) async {
    try {
      var serverId = item.serverId;
      if (serverId == null && createAttempted) {
        // 응답을 잃었거나 삭제와 겹친 CREATE를 같은 clientRequestId로 복구.
        await _createDirtyItem(item, generation);
        if (BookshelfDatabase.sessionGeneration != generation) return;
        serverId = (await _dao.getDirtyRecord(item.userBookId))?.item.serverId;
        if (serverId == null) return;
      }
      if (serverId != null) {
        if (BookshelfDatabase.sessionGeneration != generation) return;
        try {
          await _recordApi.deleteUserBook(serverId);
        } on ApiException catch (e) {
          if (e.statusCode != 404) rethrow;
        }
      }
      if (BookshelfDatabase.sessionGeneration != generation) return;
      await _dao.confirmDelete(item.userBookId);
      await _deleteManagedPendingThumbnail(item.createThumbnailPath);
    } on ApiException catch (error) {
      if (BookshelfDatabase.sessionGeneration == generation &&
          _isPermanentCreateFailure(error)) {
        await _dao.deferPush(
          item.userBookId,
          capturedUpdatedAt: item.updatedAt,
          reason: 'delete_rejected_${error.statusCode}',
        );
      }
      developer.log(
        '[책 삭제 동기화] userBookId=${item.userBookId} result=FAIL reason=retry_pending',
      );
    } catch (_) {
      developer.log(
        '[책 삭제 동기화] userBookId=${item.userBookId} result=FAIL reason=retry_pending',
      );
    }
  }

  Future<void> _pushBookInfo(DirtyRecord record, int generation) async {
    final item = record.item;
    final patch = RecordPatch.fromSnapshot(
      item,
      changedFields: record.changedFields,
    );
    var baseline = record.baseUpdatedAt;
    Map<String, dynamic>? result;
    var retryRecordAfterInfo = false;

    Future<void> saveBaseline(Map<String, dynamic> data) async {
      if (BookshelfDatabase.sessionGeneration != generation) {
        throw const ApiException('로그인 상태가 변경되었습니다.');
      }
      baseline = DateTime.parse(data['updatedAt'] as String);
      await _dao.updatePushBaseline(item.userBookId, baseline);
    }

    if (!patch.isEmpty) {
      try {
        result = await _recordApi.patchRecord(
          userBookId: item.serverId!,
          patch: patch,
          updatedAt: baseline,
        );
        await saveBaseline(result);
      } on ApiException catch (e) {
        // 쪽수를 늘린 뒤 읽은 페이지도 늘렸다면, 기존 서버 쪽수의 상한에
        // 걸릴 수 있다. 책 정보를 먼저 반영한 다음 같은 기록을 재시도한다.
        // API 문서에 세부 오류 코드가 없으므로 실제 진행률 변경이 있고
        // 그 값이 새 총쪽수 범위에 들어오는 경우에만 순서를 바꿔 재시도한다.
        if (e.statusCode != 400 ||
            item.isAudioBook ||
            patch.currentPage == null ||
            item.currentPage < 0 ||
            (item.effectiveTotalPages != null &&
                item.currentPage > item.effectiveTotalPages!)) {
          rethrow;
        }
        retryRecordAfterInfo = true;
      }
    }
    if ((await _dao.pendingOperation(item.userBookId)).deleted) return;
    final coverChanged = record.changedFields!.contains(bookCoverDirtyField);
    final localCoverPath =
        coverChanged &&
            item.coverImageUrl != null &&
            !LocalImageStore.isRemote(item.coverImageUrl!)
        ? item.coverImageUrl
        : null;
    var thumbnail = localCoverPath == null
        ? null
        : await bookCoverImageStore.resolve(localCoverPath);
    final missingCover =
        localCoverPath != null &&
        (thumbnail == null || !await thumbnail.exists());
    if (missingCover) {
      thumbnail = null;
      developer.log(
        '[책 표지 동기화] userBookId=${item.userBookId} result=FAIL reason=local_cover_missing',
      );
    }
    if (BookshelfDatabase.sessionGeneration != generation) return;
    result = await _recordApi.patchBookInfo(
      userBookId: item.serverId!,
      title: item.title,
      author: item.author,
      publisher: item.publisher,
      statsTotalPages: item.statsTotalPages,
      displayTotalPages: item.displayTotalPages,
      categoryId: item.displayCategoryId,
      coverImageUrl: coverChanged && localCoverPath == null
          ? item.coverImageUrl
          : null,
      thumbnailFile: thumbnail,
      removeThumbnail: coverChanged && item.coverImageUrl == null,
    );
    await saveBaseline(result);
    if (retryRecordAfterInfo) {
      if ((await _dao.pendingOperation(item.userBookId)).deleted) return;
      if (BookshelfDatabase.sessionGeneration != generation) return;
      result = await _recordApi.patchRecord(
        userBookId: item.serverId!,
        patch: patch,
        updatedAt: baseline,
      );
      await saveBaseline(result);
    }
    final serverItem = BookItem.fromDetailJson(
      result,
      createdAt: item.createdAt,
      localUserBookId: item.userBookId,
      clientRequestId: item.clientRequestId,
    );
    if (BookshelfDatabase.sessionGeneration != generation) return;
    final applied = await _dao.confirmPush(
      serverItem,
      capturedUpdatedAt: item.updatedAt,
      localCoverPath: missingCover ? null : localCoverPath,
      retainPendingCover: missingCover,
    );
    if (applied &&
        missingCover &&
        BookshelfDatabase.sessionGeneration == generation) {
      await _dao.deferPush(
        item.userBookId,
        capturedUpdatedAt: item.updatedAt,
        reason: 'local_cover_missing',
      );
    }
  }

  String? _formatDate(DateTime? date) =>
      date?.toIso8601String().substring(0, 10);

  /// 읽는 중·잠시 멈춤 책을 최근 수정순(내림차순)으로 돌려준다. 홈 화면 위젯도
  /// 이 순서를 그대로 쓴다. `updated_at`은 행마다 문자열 형식(시간대 표기)이 다를
  /// 수 있어 SQL이 아니라 시각 값으로 비교한다.
  Future<List<BookItem>> getReadingTab() async {
    final items = await _dao.getByStatuses([
      BookStatus.reading,
      BookStatus.paused,
    ]);
    return items..sort((a, b) {
      final byUpdated = b.updatedAt.compareTo(a.updatedAt);
      if (byUpdated != 0) return byUpdated;
      return b.createdAt.compareTo(a.createdAt);
    });
  }

  Future<BookItem?> getById(int userBookId) => _dao.getById(userBookId);

  Future<BookItem?> getByIsbn13(String isbn13) => _dao.getByIsbn13(isbn13);

  /// 같은 ISBN을 다시 추가하거나 Import하기 전에 로컬 삭제 큐가 서버까지
  /// 반영됐는지 확인한다. 화면의 삭제는 local-first라 즉시 반환되므로,
  /// 호출 시점에 이미 실행 중인 삭제 push가 있으면 같은 책별 큐에서 기다린다.
  Future<bool> flushPendingDeletesForIsbns(Iterable<String> isbns) async {
    for (final isbn13 in isbns.toSet()) {
      final pendingLocalIds = await _dao.pendingDeletesForIsbn(isbn13);
      for (final localId in pendingLocalIds) {
        await pushDirtyRecord(localId);
      }
      if ((await _dao.pendingDeletesForIsbn(isbn13)).isNotEmpty) {
        return false;
      }
    }
    return true;
  }

  Future<DateTime?> getSyncedUpdatedAt(int userBookId) =>
      _dao.getSyncedUpdatedAt(userBookId);

  Future<bool> hasPendingChanges(int userBookId) async =>
      await _dao.getDirtyRecord(userBookId) != null;

  Future<bool> hasSyncFailures() => _dao.hasSyncFailures();

  Future<void> confirmLink(
    BookItem item, {
    required DateTime capturedUpdatedAt,
  }) async {
    await _dao.confirmPush(
      item,
      capturedUpdatedAt: capturedUpdatedAt,
      updateLink: true,
    );
  }

  /// ISBN 책을 로컬에 먼저 생성하고 같은 clientRequestId로 즉시 push를
  /// 시도한다. 네트워크 실패 시에도 로컬 행과 UUID는 dirty 상태로 남아 다음
  /// [sync]에서 재사용된다.
  Future<BookItem> createIsbnBook({
    required String isbn13,
    required String title,
    String? author,
    String? publisher,
    int? statsTotalPages,
    String? coverImageUrl,
    int? categoryId,
    String? category,
    required BookStatus status,
    String? sourceType,
    double? myRating,
    String? shortReview,
    String? difficulty,
    bool wantToReread = false,
    DateTime? startedAt,
    String? finishedAt,
  }) async {
    final existing = await _dao.getByIsbn13(isbn13);
    if (existing != null) {
      throw const ApiException('이미 서재에 추가된 책입니다.', statusCode: 409);
    }

    final now = DateTime.now().toUtc();
    final local = await _dao.insertLocalCreate(
      BookItem(
        userBookId: 0,
        clientRequestId: _uuid.v4(),
        isbn13: isbn13,
        title: title,
        author: author,
        publisher: publisher,
        statsTotalPages: statsTotalPages,
        coverImageUrl: coverImageUrl,
        displayCategoryId: categoryId,
        category: category,
        status: status,
        currentPage: 0,
        myRating: myRating,
        shortReview: shortReview,
        isMasterpiece: false,
        sourceType: sourceType,
        rereadCount: 0,
        wantToReread: wantToReread,
        difficulty: difficulty,
        startedAt: startedAt,
        finishedAt: _createFinishedAt(status, finishedAt),
        tags: const [],
        createdAt: now,
        updatedAt: now,
      ),
    );
    _pushCreatedBook(local.userBookId);
    unawaited(storeShelfCovers());
    return local;
  }

  /// 사용자 직접 등록도 일반 책과 동일한 local-first/dirty 정책을 쓴다.
  /// 선택 표지는 앱 재시작 뒤 재시도할 수 있도록 로컬 생성 전에 관리
  /// 디렉터리로 복사하고, CREATE 확정 후에만 지운다.
  Future<BookItem> createCustomBook({
    required String title,
    String? author,
    String? publisher,
    int? statsTotalPages,
    int? categoryId,
    File? thumbnailFile,
    required BookStatus status,
    String? sourceType,
    double? myRating,
    String? shortReview,
    String? difficulty,
    bool wantToReread = false,
    String? finishedAt,
  }) async {
    final clientRequestId = _uuid.v4();
    // 로컬 저장 모드에서는 CREATE push가 없어 서버 재시도용 임시 표지
    // (`create_thumbnail_path`)를 만들어 봐야 올라가지도, 정리되지도 않는다.
    // 고른 표지를 곧바로 표지 저장소에 넣고 그 경로를 표지 값으로 쓴다.
    final isLocalMode = await _storageMode.isLocal();
    final localCoverPath = thumbnailFile != null
        ? await bookCoverImageStore.saveSelected(thumbnailFile.path)
        : null;
    final thumbnailPath = isLocalMode
        ? null
        : await _persistPendingThumbnail(thumbnailFile, clientRequestId);
    final now = DateTime.now().toUtc();
    late final BookItem local;
    try {
      local = await _dao.insertLocalCreate(
        BookItem(
          userBookId: 0,
          clientRequestId: clientRequestId,
          createThumbnailPath: thumbnailPath,
          coverImageUrl: localCoverPath,
          title: title,
          author: author,
          publisher: publisher,
          statsTotalPages: statsTotalPages,
          displayCategoryId: categoryId,
          status: status,
          currentPage: 0,
          myRating: myRating,
          shortReview: shortReview,
          isMasterpiece: false,
          sourceType: sourceType,
          rereadCount: 0,
          wantToReread: wantToReread,
          difficulty: difficulty,
          finishedAt: _createFinishedAt(status, finishedAt),
          tags: const [],
          createdAt: now,
          updatedAt: now,
        ),
      );
    } catch (_) {
      await _deleteManagedPendingThumbnail(thumbnailPath);
      await bookCoverImageStore.delete(localCoverPath);
      rethrow;
    }
    _pushCreatedBook(local.userBookId);
    return local;
  }

  void _pushCreatedBook(int userBookId) {
    unawaited(
      pushDirtyRecord(userBookId).catchError((Object e) {
        developer.log(
          '[책 생성 동기화] userBookId=$userBookId result=FAIL reason=push_failed',
        );
      }),
    );
  }

  DateTime? _createFinishedAt(BookStatus status, String? value) {
    if (value != null) return DateTime.parse(value);
    if (status != BookStatus.finished) return null;
    final kstNow = DateTime.now().toUtc().add(const Duration(hours: 9));
    return DateTime(kstNow.year, kstNow.month, kstNow.day);
  }

  Future<String?> _persistPendingThumbnail(
    File? source,
    String clientRequestId,
  ) async {
    if (source == null) return null;
    final root = await getApplicationSupportDirectory();
    final directory = Directory(
      path.join(root.path, 'pending_book_thumbnails'),
    );
    await directory.create(recursive: true);
    final extension = path.extension(source.path).toLowerCase();
    final target = path.join(directory.path, '$clientRequestId$extension');
    return (await source.copy(target)).path;
  }

  Future<void> _deleteManagedPendingThumbnail(String? thumbnailPath) async {
    if (thumbnailPath == null || thumbnailPath.isEmpty) return;
    try {
      final root = await getApplicationSupportDirectory();
      final managedDirectory = path.normalize(
        path.absolute(path.join(root.path, 'pending_book_thumbnails')),
      );
      final targetPath = path.normalize(path.absolute(thumbnailPath));
      if (!path.isWithin(managedDirectory, targetPath)) return;
      final file = File(targetPath);
      if (await file.exists()) await file.delete();
    } catch (_) {
      developer.log('[책 CREATE 표지 정리] result=FAIL reason=local_file_error');
    }
  }

  /// 책 기록 화면에서 서버 PATCH가 성공한 뒤 그 결과를 로컬에 반영한다.
  /// [syncedUpdatedAt]은 응답에 실제 서버 updated_at이 함께 내려오는
  /// 호출(책 정보 PATCH)만 넘긴다 — [BookshelfDao.upsertOne] 참고.
  Future<void> upsertLocal(BookItem item, {DateTime? syncedUpdatedAt}) =>
      _dao.upsertOne(item, syncedUpdatedAt: syncedUpdatedAt);

  /// 서재에서 책을 삭제한 뒤(서버 DELETE 성공 또는 로컬 저장 모드) 로컬
  /// 행과 그 아래 기록·이미지 파일까지 정리한다. 파일 경로는 행을 지우면
  /// 알 수 없으므로 먼저 모은다.
  Future<void> deleteLocal(
    int userBookId, {
    bool queueServerDelete = false,
  }) async {
    final generation = BookshelfDatabase.sessionGeneration;
    final images = await _dao.findLocalImagePathsForBook(userBookId);
    if (generation != BookshelfDatabase.sessionGeneration) return;
    await _dao.deleteOne(userBookId, queueServerDelete: queueServerDelete);
    for (final path in images.memoImages) {
      await noteMemoImageStore.delete(path);
    }
    for (final path in images.reflectionImages) {
      await reflectionImageStore.delete(path);
    }
    await deleteCoverFileIfUnused(images.coverImage);
    if (queueServerDelete) _pushCreatedBook(userBookId);
  }

  /// 책 기록 화면의 필드 수정을 로컬에 즉시 반영하고 dirty로 표시한다.
  /// [changedFields]는 이번 수정이 건드린 PATCH 필드 이름
  /// ([RecordPatch.changedFields])으로, 나중에 push할 요청이 그 필드만
  /// 담도록 로컬에 함께 남긴다. 서버 반영은 호출부가 이어서
  /// [pushDirtyRecord]로 트리거한다.
  Future<void> applyLocalEdit(
    BookItem item, {
    required Set<String> changedFields,
    bool coverRemoved = false,
  }) => _dao.applyLocalEdit(
    item,
    changedFields: changedFields,
    coverRemoved: coverRemoved,
  );

  Future<bool> isCoverRemoved(int userBookId) =>
      _dao.isCoverRemoved(userBookId);

  Future<bool> applyCatalogFill(
    int userBookId, {
    required String isbn13,
    required CatalogFill? Function(BookItem current, bool coverRemoved) compute,
  }) => _dao.applyCatalogFill(userBookId, isbn13: isbn13, compute: compute);

  Future<List<BookItem>> getGridTab(BookStatus status) => _dao.getGrid(status);

  Future<List<BookItem>> getFinished() => _dao.getFinished();

  Future<List<BookItem>> searchBooks(ShelfFilter filter) =>
      _dao.searchBooks(filter);

  Future<List<String>> getDistinctCategories() => _dao.getDistinctCategories();

  Future<List<BookTag>> getDistinctTags() => _dao.getDistinctTags();

  Future<void> markIsbnLinkDismissed(int userBookId) =>
      _dao.markIsbnLinkDismissed(userBookId);

  Future<Set<int>> getDismissedIsbnLinkUserBookIds() =>
      _dao.getDismissedIsbnLinkUserBookIds();

  Future<DateTime?> getLastSyncedAt() => _dao.getLastSyncedAt();

  Future<bool> getPrivacySetting() => _api.getPrivacySetting();

  Future<bool> setPrivacySetting(bool isFinishedBooksPublic) {
    return _api.patchPrivacySetting(
      isFinishedBooksPublic: isFinishedBooksPublic,
    );
  }

  /// 다음 사용자에게 이전 계정의 책장이 보이지 않도록 로컬 DB를 비운다(다른 계정
  /// 로그인·계정 기록을 지우고 시작·회원 탈퇴 — 로그아웃만으로는 비우지 않는다).
  Future<void> clearLocal() => BookshelfDatabase.clearAll();

  /// 카테고리 마스터 목록. 로컬 캐시가 있으면(계정 무관 데이터라 로그아웃해도
  /// 유지됨) 그대로 반환하고, 없으면 서버에서 받아와 캐시를 채운 뒤 반환한다.
  Future<List<BookCategory>> getCategories() async {
    final cached = await _categoryDao.getAll();
    if (cached.isNotEmpty) return cached;
    return refreshCategories();
  }

  Future<List<BookCategory>> getCachedCategories() => _categoryDao.getAll();

  /// 진행 중인 [refreshCategories] 호출. 로그인 직후 강제 갱신
  /// ([AuthNotifier._prefetchCategories])과 [MainShell]의 stale 체크가 거의
  /// 동시에 들어와도 서버 호출은 한 번만 나가도록 공유한다.
  Future<List<BookCategory>>? _categoryRefreshInFlight;

  /// 로그인 시 호출: 캐시 유무와 상관없이 서버에서 다시 받아와 로컬 캐시를
  /// 통째로 교체한다.
  Future<List<BookCategory>> refreshCategories() {
    final inFlight = _categoryRefreshInFlight;
    if (inFlight != null) return inFlight;

    final future = _doRefreshCategories().whenComplete(
      () => _categoryRefreshInFlight = null,
    );
    _categoryRefreshInFlight = future;
    return future;
  }

  Future<List<BookCategory>> _doRefreshCategories() async {
    final categories = await _api.getCategories();
    if (categories.isNotEmpty) {
      await _categoryDao.replaceAll(categories);
    }
    return categories;
  }

  /// 마지막 갱신이 [throttle]보다 오래됐을 때만 서버에서 다시 받아온다(앱
  /// 실행/포그라운드 전환용). 카테고리는 거의 바뀌지 않는 전역 데이터라
  /// 책장 동기화([BookshelfSyncController.syncIfStale])보다 훨씬 긴 주기를
  /// 쓴다. 실제로 서버를 다시 불렀으면 true를 반환한다.
  Future<bool> refreshCategoriesIfStale({
    Duration throttle = const Duration(hours: 24),
  }) async {
    final lastRefreshed = await _categoryDao.getLastRefreshedAt();
    if (lastRefreshed != null &&
        DateTime.now().difference(lastRefreshed) <= throttle) {
      return false;
    }
    await refreshCategories();
    return true;
  }
}
