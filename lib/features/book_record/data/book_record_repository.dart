import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import '../../../core/network/api_exception.dart';
import '../../../core/network/patch_field.dart';
import '../../book_detail/data/book_detail_api.dart';
import '../../book_detail/models/book_detail.dart';
import '../../book_search/models/book_search_item.dart';
import '../../bookshelf/data/bookshelf_database.dart';
import '../../bookshelf/data/bookshelf_dao.dart'
    show CatalogFill, bookInfoDirtyField, bookCoverDirtyField;
import '../../bookshelf/data/bookshelf_repository.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/models/book_status.dart';
import '../../bookshelf/models/book_tag.dart';
import '../../bookshelf/models/record_patch.dart';
import '../../bookshelf/services/book_cover_image_store.dart';
import '../../storage_mode/data/storage_mode_store.dart';
import '../../tag/data/tag_repository.dart';
import 'book_record_api.dart';

/// 출처와 쪽수는 함께 로컬 저장하므로 서버 실패를 화면에 반환하지 않는다.
/// 기존 컨트롤러와의 호환을 위해 결과 형태를 유지한다.
typedef SourceTypeUpdateResult = ({BookItem item, ApiException? error});

/// 책 기록 상세 화면의 source of truth. 조회는 [BookshelfRepository]의 로컬
/// DB만 사용한다.
///
/// 기록·책 정보·표지 수정과 삭제는 로컬에 먼저 반영한다. 네트워크 실패는
/// dirty로 남겨 조용히 재시도한다. ISBN 연결만 서버 확인 후 반영하며,
/// 같은 책의 미전송 편집과 순서를 맞춘다. 저장 모드별 기존 태그/ISBN
/// 정책은 유지한다.
///
/// 각 쓰기 메서드는 API 호출 *전* [BookshelfDatabase.sessionGeneration]을
/// 기억해 뒀다가, 응답을 받은 뒤 값이 바뀌었으면(그사이 로그아웃 등으로
/// [BookshelfDatabase.clearAll]이 실행됨) 로컬 DB에 쓰지 않고 결과를 버린다.
/// `BookshelfRepository.sync()`가 증분/전체 동기화에 쓰는 것과 동일한
/// 보호 장치다 — 그러지 않으면 로그아웃 직전에 시작된 PATCH/삭제 응답이
/// 늦게 도착했을 때 방금 비운 DB에 이전 계정의 책을 다시 채워 넣을 수 있다.
class BookRecordRepository {
  BookRecordRepository({
    required this._api,
    required this._bookshelfRepository,
    required this._tagRepository,
    required this._catalogApi,
    StorageModeStore? storageMode,
  }) : _storageMode = storageMode ?? storageModeStore;

  final BookRecordApi _api;
  final BookshelfRepository _bookshelfRepository;
  final TagRepository _tagRepository;

  /// ISBN 카탈로그 조회(`GET /api/books/{isbn}`) — [fetchCatalogForAutofill] 전용.
  final BookDetailApi _catalogApi;
  final StorageModeStore _storageMode;

  Future<BookItem?> getLocal(int userBookId) =>
      _bookshelfRepository.getById(userBookId);

  /// 로컬에 즉시 반영하고 그 결과를 반환한다. 서버 반영은 기다리지 않고
  /// [BookshelfRepository.pushDirtyRecord]로 뒤에서 조용히 시도한다 —
  /// 실패해도 이 메서드는 예외를 던지지 않는다(호출부인
  /// [BookRecordController]가 로딩/에러 UI 없이 즉시 반영된 것처럼
  /// 보여줘야 하므로). push 자체의 스냅샷 구성·경합 처리·재시도 정책은
  /// [BookshelfRepository.pushDirtyRecord]가 전담한다 — 책 기록 화면에서의
  /// 즉시 push와 동기화 시점의 일괄 재시도가 같은 로직을 공유해야, 두
  /// 경로가 동시에 실행돼도(연속 편집 도중 앱이 포그라운드로 전환되는 등)
  /// 서로의 결과를 덮어쓰지 않는다.
  ///
  /// 로컬 행이 없으면(다른 기기에서 이미 삭제됨 등) 아무 것도 하지 않고
  /// null을 반환한다 — 존재하지 않는 책을 오프라인 편집으로 되살릴 수는
  /// 없다.
  Future<BookItem?> updateRecord(int userBookId, RecordPatch patch) async {
    final expectedGeneration = BookshelfDatabase.sessionGeneration;
    final current = await _bookshelfRepository.getById(userBookId);
    if (current == null) return null;
    if (patch.isEmpty) return current;

    final merged = current.copyWithRecord(
      patch,
      updatedAt: DateTime.now().toUtc(),
    );

    if (BookshelfDatabase.sessionGeneration != expectedGeneration) {
      return null;
    }
    await _bookshelfRepository.applyLocalEdit(
      merged,
      changedFields: patch.changedFields,
    );

    unawaited(_bookshelfRepository.pushDirtyRecord(userBookId));

    return merged;
  }

  Future<BookItem> updateBookInfo(
    int userBookId, {
    required String title,
    String? author,
    String? publisher,
    int? statsTotalPages,
    int? displayTotalPages,
    int? categoryId,
    String? coverImageUrl,
    File? thumbnailFile,
    bool removeThumbnail = false,
  }) async {
    final generation = BookshelfDatabase.sessionGeneration;
    final current = await _requireLocal(userBookId);
    return _updateBookInfoLocally(
      current,
      generation: generation,
      title: title,
      author: author,
      publisher: publisher,
      statsTotalPages: statsTotalPages,
      displayTotalPages: displayTotalPages,
      categoryId: categoryId,
      coverImageUrl: coverImageUrl,
      thumbnailFile: thumbnailFile,
      removeThumbnail: removeThumbnail,
    );
  }

  /// 출처와 쪽수를 하나의 로컬 편집으로 저장한다. 재전송 시 기록 PATCH와
  /// book-info PATCH의 순서는 BookshelfRepository가 처리한다.
  Future<SourceTypeUpdateResult> updateSourceType(
    int userBookId, {
    required String sourceType,
    required PatchField<String>? platformName,
    PatchField<int>? displayTotalPages,
  }) async {
    final generation = BookshelfDatabase.sessionGeneration;
    final current = await _requireLocal(userBookId);
    final newDisplayTotalPages = displayTotalPages.applyTo(
      current.displayTotalPages,
    );
    final newEffectiveTotalPages = sourceType == 'EBOOK'
        ? (newDisplayTotalPages ?? current.statsTotalPages)
        : current.statsTotalPages;
    final adjusted = sourceType == current.sourceType
        // 출처는 그대로고 전자책 쪽수만 바뀐 경우는 출처 전환이 아니므로
        // 초기화 대신 새 전체 쪽수로 클램프한다(책 정보 수정과 같은 취급).
        ? current.clampCurrentPageTo(newEffectiveTotalPages)
        : current.normalizedCurrentPageForSourceChange(
            newSourceType: sourceType,
            newEffectiveTotalPages: newEffectiveTotalPages,
          );
    final patch = RecordPatch(
      currentPage: adjusted == current.currentPage ? null : adjusted,
      sourceType: PatchField.value(sourceType),
      platformName: platformName,
    );
    var updated = current.copyWithRecord(
      patch,
      updatedAt: DateTime.now().toUtc(),
    );
    if (displayTotalPages != null) {
      updated = updated.copyWithBookInfo(
        title: updated.title,
        author: updated.author,
        publisher: updated.publisher,
        statsTotalPages: updated.statsTotalPages,
        displayTotalPages: displayTotalPages.requestValue,
        displayCategoryId: updated.displayCategoryId,
        category: updated.category,
        coverImageUrl: updated.coverImageUrl,
        isbn13: updated.isbn13,
        bookId: updated.bookId,
        updatedAt: updated.updatedAt,
      );
    }
    _validateBookInfo(updated);
    _checkGeneration(generation);
    await _bookshelfRepository.applyLocalEdit(
      updated,
      changedFields: {
        ...patch.changedFields,
        if (displayTotalPages != null) bookInfoDirtyField,
      },
    );
    unawaited(_bookshelfRepository.pushDirtyRecord(userBookId));
    return (item: updated, error: null);
  }

  /// ISBN 연결/재연결/연결 해제(`PATCH /api/me/books/:userBookId/link`).
  /// 연결·재연결이면 응답의 display 필드(제목/저자/출판사/총쪽수/표지/
  /// 카테고리)가 새로 연결한 책 기준으로 갱신돼 돌아오고, 해제([isbn13]이
  /// null)면 그 필드들은 기존값을 유지한 채 isbn13/bookId만 null이 된다
  /// (api-doc 기준) — 어느 쪽이든 응답을 그대로 로컬에 반영하면 된다.
  Future<BookItem> linkBook(
    int userBookId, {
    required String? isbn13,
    BookSearchItem? linkedBook,
  }) async {
    final expectedGeneration = BookshelfDatabase.sessionGeneration;
    final current = await _requireLocal(userBookId);
    if (await _storageMode.isLocal()) {
      return _linkBookLocally(current, isbn13: isbn13, linkedBook: linkedBook);
    }
    await _api.prepareLink();
    _checkGeneration(expectedGeneration);
    await _bookshelfRepository.pushDirtyRecord(userBookId);
    _checkGeneration(expectedGeneration);
    return _bookshelfRepository.runSerializedForBook(userBookId, () async {
      final latest = await _requireLocal(userBookId);
      if (latest.serverId == null ||
          await _bookshelfRepository.hasPendingChanges(userBookId)) {
        throw const ApiException('서버에 기록을 동기화한 뒤 다시 연결해주세요.');
      }
      _checkGeneration(expectedGeneration);
      final data = await _api.patchLink(
        userBookId: latest.serverId!,
        isbn13: isbn13,
      );
      return _persist(latest, data, expectedGeneration);
    });
  }

  /// 태그 추가. 로컬 우선이다 — 즉시 로컬에 반영하고, 서버 push는
  /// [TagRepository]가 뒤에서 조용히 시도한다(실패해도 dirty로 남아 다음
  /// 동기화가 재시도한다). 로컬 저장 모드(계정 없이 쓰는 사용자 포함)에서는
  /// 그 push 자체가 생략되므로([TagRepository._pushOneMapping]) 서버 없이도
  /// 태그를 그대로 쓸 수 있다. [BookItem.tags]는 저장된 값이 아니라 조회 시점에
  /// `tag`/`user_book_tag_map`을 조인한 값이므로([BookshelfDao._attachTags]),
  /// 로컬 반영 직후 다시 읽기만 하면 최신 태그가 그대로 보인다.
  Future<BookItem> addTag(int userBookId, String name) async {
    final current = await _requireLocal(userBookId);
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const ApiException('태그명을 입력해주세요.');
    if (trimmed.length > 15) {
      throw const ApiException('태그명은 최대 15자까지 입력할 수 있습니다.');
    }
    if (current.tags.length >= 10) {
      throw const ApiException('태그는 책당 최대 10개까지 추가할 수 있습니다.');
    }
    await _tagRepository.addTag(userBookId: userBookId, name: trimmed);
    return _requireLocal(userBookId);
  }

  /// [tagId]는 서버 태그 ID가 아니라 로컬 태그 ID다(`BookItem.tags`에 담긴
  /// [BookTag.id] 그대로) — 오프라인에서 막 추가한 태그는 서버 ID가 아직
  /// 없을 수 있어, 화면은 항상 로컬 ID로 태그를 가리킨다.
  Future<BookItem> removeTag(int userBookId, int tagId) async {
    await _requireLocal(userBookId);
    await _tagRepository.removeTag(userBookId: userBookId, tagLocalId: tagId);
    return _requireLocal(userBookId);
  }

  Future<List<BookTag>> getTagSuggestions() async {
    final tags = await _tagRepository.getTagsByUsage();
    return tags.map((tag) => BookTag(id: tag.id, name: tag.name)).toList();
  }

  Future<Map<String, List<String>>> getPlatformOptions() =>
      _api.getPlatformOptions();

  Future<void> deleteBook(int userBookId) async {
    final generation = BookshelfDatabase.sessionGeneration;
    await _requireLocal(userBookId);
    final isLocal = await _storageMode.isLocal();
    _checkGeneration(generation);
    await _bookshelfRepository.deleteLocal(
      userBookId,
      queueServerDelete: !isLocal,
    );
  }

  /// 로컬 저장 모드에서 ISBN이 있는 책의 비어 있는 서지 정보를 ISBN 카탈로그
  /// (`GET /api/books/{isbn13}`)로 채운다. 서버의 카탈로그 자동 보완과 같은
  /// 규칙이며, 이미 값이 있는 필드는 덮어쓰지 않는다.
  ///
  /// - 표지: 설정된 적 없을 때만(직접 지운 표지는 제외), http(s) URL일 때
  /// - 저자·출판사: null 또는 공백일 때
  /// - 종이책 쪽수: null일 때. 오디오북이 아니고 전자책 쪽수가 없으면 현재
  ///   쪽수 이상일 때만 채우고, 완독인데 현재 쪽수가 0이면 그 쪽수로 맞춘다
  /// - 카테고리는 저장하지 않는다(표시할 때 대체)
  ///
  /// 서버 저장 모드는 [fillMissingFromServer]로 서버가 채우게 하고 값은
  /// 동기화로 받으므로 여기서는 하지 않는다.
  ///
  /// 조회([fetchCatalogForAutofill])와 반영([applyCatalogAutofill])을 나눠,
  /// 호출부가 반영만 다른 편집과 같은 순서 체인에 넣을 수 있게 한다. [isbn13]은
  /// 호출부가 화면에서 읽은 ISBN으로, 그새 다른 ISBN으로 바뀌었으면 요청하지
  /// 않는다. 채울 것이 없거나 조회에 실패하면 조용히 null을 반환한다.
  Future<({BookDetail detail, int generation})?> fetchCatalogForAutofill(
    int userBookId, {
    required String isbn13,
  }) async {
    final generation = BookshelfDatabase.sessionGeneration;
    if (!await _storageMode.isLocal()) return null;
    final before = await _bookshelfRepository.getById(userBookId);
    if (before == null || before.isbn13 != isbn13) return null;
    final coverRemoved = await _bookshelfRepository.isCoverRemoved(userBookId);
    if (!_needsCatalogFill(before, coverRemoved: coverRemoved)) return null;
    // 위 조회 사이 저장 모드가 바뀌었을 수 있어 요청 직전에 한 번 더 본다.
    if (!await _storageMode.isLocal()) return null;
    try {
      final detail = await _catalogApi.getBookDetail(isbn13);
      return (detail: detail, generation: generation);
    } catch (error) {
      developer.log(
        '[카탈로그 자동 보완] userBookId=$userBookId result=FAIL '
        'reason=catalog_fetch_failed exception=${error.runtimeType}',
      );
      return null;
    }
  }

  /// [fetchCatalogForAutofill] 결과를 반영한다. 판단과 저장은 DAO 트랜잭션
  /// 안에서 최신 행으로 다시 하고 채울 컬럼만 갱신하므로, 조회하는 동안 한
  /// 사용자 편집(표지·출처·ISBN 재연결 등)을 덮어쓰지 않는다. 사용자 편집
  /// 상태(updated_at·dirty·재시도)도 바꾸지 않는다. 채웠으면 갱신된 책을
  /// 반환한다.
  ///
  /// 저장 모드가 그사이 서버로 바뀌어 늦게 반영되더라도 dirty가 아니라
  /// 서버로 보내지 않고, 서버가 같은 규칙으로 채운 값을 동기화로 받는다.
  Future<BookItem?> applyCatalogAutofill(
    int userBookId, {
    required String isbn13,
    required BookDetail detail,
    required int generation,
  }) async {
    if (BookshelfDatabase.sessionGeneration != generation) return null;
    if (!await _storageMode.isLocal()) return null;
    var filled = const <String>[];
    final applied = await _bookshelfRepository.applyCatalogFill(
      userBookId,
      isbn13: isbn13,
      compute: (current, coverRemoved) {
        if (BookshelfDatabase.sessionGeneration != generation) return null;
        final fill = _catalogFill(current, detail, coverRemoved: coverRemoved);
        filled = fill?.filled ?? const [];
        return fill?.values;
      },
    );
    if (!applied) return null;
    developer.log(
      '[카탈로그 자동 보완] userBookId=$userBookId result=SUCCESS '
      'fields=${filled.join(',')}',
    );
    return _bookshelfRepository.getById(userBookId);
  }

  Future<bool> isLocalStorage() => _storageMode.isLocal();

  /// 서버 저장 모드의 카탈로그 자동 보완 요청. 서버는 상세 조회
  /// (`GET /api/me/books/{userBookId}`) 때 빈 서지 정보를 카탈로그로 채워
  /// 저장하고 updatedAt을 올리므로, 앱은 조회로 채우게만 하고 값은 동기화로
  /// 받는다(응답 값을 로컬에 직접 쓰지 않는다).
  ///
  /// 카탈로그에 없는 ISBN은 조회마다 서버가 외부 도서 API를 부르므로, 로컬
  /// 행에 serverId·[isbn13]이 있고 채울 후보([_needsCatalogFill])가 있을
  /// 때만 요청한다.
  ///
  /// 서버로 아직 보내지 못한 수정(dirty)이 있으면 요청하지 않는다. 보완이
  /// 서버 updatedAt을 올리면 그 수정의 PATCH가 409를 받고, 충돌 처리에서
  /// 보완 시각이 더 최신으로 판정돼 수정이 버려질 수 있기 때문이다. 수정이
  /// 반영된 뒤 다음 진입에서 다시 시도한다.
  ///
  /// 조회가 성공하면 [sync](기존 증분 동기화)로 서버가 채운 값을 받는다.
  /// 진행 중이던 동기화에 합류해 조회 뒤 변경을 못 받았으면(마지막으로 반영한
  /// 서버 시각이 아직 조회 응답의 updatedAt보다 이전) 한 번 더 동기화한다.
  /// [isActive]가 false가 되면(화면 닫힘) 다음 단계로 가지 않는다. 로그아웃
  /// (세션 세대 변경)·저장 모드 전환 뒤에도 동기화하지 않는다.
  ///
  /// 실패는 모두 조용히 무시한다. 동기화했으면 true.
  Future<bool> fillMissingFromServer(
    int userBookId, {
    required String isbn13,
    required Future<void> Function() sync,
    bool Function()? isActive,
  }) async {
    bool active() => isActive?.call() ?? true;
    try {
      final requested = await _requestServerCatalogFill(
        userBookId,
        isbn13: isbn13,
        isActive: active,
      );
      if (requested == null) return false;
      var synced = false;
      for (var attempt = 0; attempt < 2; attempt++) {
        if (attempt > 0 &&
            !await _isBehindServer(userBookId, requested.serverUpdatedAt)) {
          return synced;
        }
        // 세대·저장 모드·화면 상태는 sync 직전(모든 비동기 조회 뒤)에 본다.
        if (!active() ||
            !await _canSyncAfterServerFill(requested.generation) ||
            !active()) {
          return synced;
        }
        await sync();
        synced = true;
      }
      return synced;
    } catch (error) {
      developer.log(
        '[카탈로그 자동 보완] userBookId=$userBookId result=FAIL '
        'reason=server_fill_failed exception=${error.runtimeType}',
      );
      return false;
    }
  }

  /// 성공하면 서버의 updatedAt과 요청 시점의 세션 세대, 요청하지 않았거나
  /// 실패하면 null.
  Future<({DateTime serverUpdatedAt, int generation})?>
  _requestServerCatalogFill(
    int userBookId, {
    required String isbn13,
    required bool Function() isActive,
  }) async {
    final generation = BookshelfDatabase.sessionGeneration;
    if (await _storageMode.isLocal()) return null;
    final current = await _bookshelfRepository.getById(userBookId);
    final serverId = current?.serverId;
    if (current == null || serverId == null || current.isbn13 != isbn13) {
      return null;
    }
    final coverRemoved = await _bookshelfRepository.isCoverRemoved(userBookId);
    if (!_needsCatalogFill(current, coverRemoved: coverRemoved)) return null;
    if (await _bookshelfRepository.hasPendingChanges(userBookId)) return null;
    // 위 조회 사이 저장 모드·세션·화면이 바뀌었을 수 있어 요청 직전에 한 번
    // 더 본다(닫힌 화면 때문에 서버 보완·외부 조회를 일으키지 않는다).
    if (await _storageMode.isLocal() ||
        BookshelfDatabase.sessionGeneration != generation ||
        !isActive()) {
      return null;
    }
    try {
      // 상세 조회 자체가 보완 요청이다. 본문은 updatedAt만 쓴다.
      final serverUpdatedAt = await _api.getRecordUpdatedAt(serverId);
      return (serverUpdatedAt: serverUpdatedAt, generation: generation);
    } catch (error) {
      developer.log(
        '[카탈로그 자동 보완] userBookId=$userBookId result=FAIL '
        'reason=server_detail_failed exception=${error.runtimeType}',
      );
      return null;
    }
  }

  /// 조회한 세션이 그대로이고 아직 서버 저장 모드인지.
  Future<bool> _canSyncAfterServerFill(int generation) async =>
      BookshelfDatabase.sessionGeneration == generation &&
      !await _storageMode.isLocal() &&
      BookshelfDatabase.sessionGeneration == generation;

  /// 서버가 채운 변경을 아직 받지 못했는지. 로컬 편집 시각(updatedAt)이
  /// 아니라 마지막으로 반영한 서버 시각(synced_updated_at)과 비교한다.
  Future<bool> _isBehindServer(int userBookId, DateTime serverUpdatedAt) async {
    final synced = await _bookshelfRepository.getSyncedUpdatedAt(userBookId);
    return synced == null || synced.isBefore(serverUpdatedAt);
  }

  static bool _isBlank(String? value) => value == null || value.trim().isEmpty;

  /// 카탈로그로 채울 후보가 하나라도 있는지.
  bool _needsCatalogFill(BookItem current, {required bool coverRemoved}) =>
      (current.coverImageUrl == null && !coverRemoved) ||
      _isBlank(current.author) ||
      _isBlank(current.publisher) ||
      current.statsTotalPages == null;

  /// [current]의 빈 필드 중 [detail]로 채울 값. 채울 것이 없으면 null.
  ({CatalogFill values, List<String> filled})? _catalogFill(
    BookItem current,
    BookDetail detail, {
    required bool coverRemoved,
  }) {
    final filled = <String>[];
    String? pick(bool needed, String? value, String name) {
      if (!needed || _isBlank(value)) return null;
      filled.add(name);
      return value!.trim();
    }

    final cover = current.coverImageUrl == null && !coverRemoved
        ? _normalizedHttpUrl(detail.coverUrl)
        : null;
    if (cover != null) filled.add('cover');
    final author = pick(_isBlank(current.author), detail.author, 'author');
    final publisher = pick(
      _isBlank(current.publisher),
      detail.publisher,
      'publisher',
    );

    int? pages;
    int? currentPage;
    final pageCount = detail.pageCount;
    if (current.statsTotalPages == null && pageCount > 0) {
      // 오디오북(진행률 %)이나 전자책 쪽수가 따로 있는 책은 종이책 쪽수가
      // 진행 기준이 아니라 현재 쪽수와 비교하지 않는다.
      final pagesAreProgressBase =
          current.sourceType != 'AUDIO_BOOK' &&
          current.displayTotalPages == null;
      if (!pagesAreProgressBase) {
        pages = pageCount;
      } else if (current.currentPage <= pageCount) {
        pages = pageCount;
        if (current.status == BookStatus.finished && current.currentPage == 0) {
          currentPage = pageCount;
        }
      }
      if (pages != null) filled.add('statsTotalPages');
    }

    if (filled.isEmpty) return null;
    return (
      values: (
        coverImageUrl: cover,
        author: author,
        publisher: publisher,
        statsTotalPages: pages,
        currentPage: currentPage,
      ),
      filled: filled,
    );
  }

  /// http(s) URL이면 스킴·호스트를 소문자로 정규화해 돌려준다. 표시·파일
  /// 정리·Import가 원격 표지를 소문자 접두사로 구분하기 때문이다.
  String? _normalizedHttpUrl(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return uri.replace(scheme: scheme, host: uri.host.toLowerCase()).toString();
  }

  /// 입력값과 선택한 표지 사본을 로컬 저장하고 업로드는 뒤에서 시도한다.
  Future<BookItem> _updateBookInfoLocally(
    BookItem current, {
    required int generation,
    required String title,
    String? author,
    String? publisher,
    int? statsTotalPages,
    int? displayTotalPages,
    int? categoryId,
    String? coverImageUrl,
    File? thumbnailFile,
    bool removeThumbnail = false,
  }) async {
    final previousCover = current.coverImageUrl;
    final String? nextCover;
    if (removeThumbnail) {
      nextCover = null;
    } else if (thumbnailFile != null) {
      nextCover = await _saveLocalCover(thumbnailFile);
    } else {
      nextCover = coverImageUrl ?? previousCover;
    }

    final withNewInfo = current.copyWithBookInfo(
      title: title,
      author: author,
      publisher: publisher,
      statsTotalPages: statsTotalPages,
      displayTotalPages: displayTotalPages,
      displayCategoryId: categoryId,
      // 카테고리 이름은 서버 응답으로만 오던 값이라, 선택이 바뀌면 이름은
      // 비워 두고 ID만 남긴다(화면은 ID로 마스터 목록에서 이름을 찾는다).
      category: categoryId == current.displayCategoryId
          ? current.category
          : null,
      coverImageUrl: nextCover,
      isbn13: current.isbn13,
      bookId: current.bookId,
      updatedAt: DateTime.now().toUtc(),
    );
    // 전체 쪽수를 줄여 현재 읽은 쪽수를 넘게 되면 에러로 막지 않고 새 전체
    // 쪽수로 현재 읽은 쪽수를 자동으로 낮춘다(완독이든 읽는 중이든 전체
    // 쪽수를 넘는 값은 존재할 수 없으므로 둘 다 새 전체 쪽수에 맞춘다).
    final clampedCurrentPage = withNewInfo.clampCurrentPageTo(
      withNewInfo.effectiveTotalPages,
    );
    final currentPageClamped = clampedCurrentPage != withNewInfo.currentPage;
    final updated = currentPageClamped
        ? withNewInfo.copyWithRecord(
            RecordPatch(currentPage: clampedCurrentPage),
            updatedAt: withNewInfo.updatedAt,
          )
        : withNewInfo;
    try {
      _validateBookInfo(updated);
      _checkGeneration(generation);
    } catch (_) {
      if (thumbnailFile != null && nextCover != previousCover) {
        await bookCoverImageStore.delete(nextCover);
      }
      rethrow;
    }
    await _bookshelfRepository.applyLocalEdit(
      updated,
      changedFields: {
        bookInfoDirtyField,
        if (nextCover != previousCover) bookCoverDirtyField,
        if (currentPageClamped) RecordPatch.fieldCurrentPage,
      },
      // 직접 지운 표지는 카탈로그 자동 보완([applyCatalogAutofill])이
      // 되살리지 않게 "설정된 적 없음"과 구분해 둔다.
      coverRemoved: removeThumbnail,
    );
    unawaited(_bookshelfRepository.pushDirtyRecord(current.userBookId));
    // 더 이상 쓰지 않는 이전 로컬 표지 파일을 정리한다(서버 URL이면 무시).
    if (previousCover != nextCover) {
      await _bookshelfRepository.deleteCoverFileIfUnused(
        previousCover,
        except: nextCover,
      );
    }
    developer.log(
      '[책 정보 수정] userBookId=${current.userBookId} '
      'result=SUCCESS mode=local_first',
    );
    return updated;
  }

  void _validateBookInfo(BookItem item) {
    if (item.title.trim().isEmpty ||
        item.title.length > 255 ||
        (item.author?.length ?? 0) > 255 ||
        (item.publisher?.length ?? 0) > 255) {
      throw const ApiException('제목은 필수이며 제목·저자·출판사는 255자까지 입력할 수 있습니다.');
    }
    if ((item.statsTotalPages ?? 0) < 0 || (item.displayTotalPages ?? 0) < 0) {
      throw const ApiException('쪽수는 0 이상이어야 합니다.');
    }
  }

  /// 로컬 저장 모드의 ISBN 연결/해제. 연결할 책의 표시 정보([linkedBook])를
  /// 함께 받으면 제목·저자 등도 그 책 기준으로 갱신한다 — 서버 `bookId`는
  /// 알 수 없으므로 비운다(로컬에서는 쓰지 않는 값이다).
  Future<BookItem> _linkBookLocally(
    BookItem current, {
    required String? isbn13,
    BookSearchItem? linkedBook,
  }) async {
    // 서버 연결(409)과 같은 기준으로, 다른 책이 이미 쓰는 ISBN은 연결하지
    // 않는다. 같은 ISBN의 활성 책이 둘이 되면 동기화 켜기(Import)가 서버의
    // ISBN 1:1 규칙에 걸려 전체가 실패한다(§ items 문서 ISBN13 활성 행 단일성).
    if (isbn13 != null) {
      final sameIsbn = await _bookshelfRepository.getByIsbn13(isbn13);
      if (sameIsbn != null && sameIsbn.userBookId != current.userBookId) {
        throw const ApiException('이미 다른 책에 연결된 ISBN입니다.', statusCode: 409);
      }
    }
    final updated = current.copyWithBookInfo(
      title: linkedBook?.title ?? current.title,
      author: linkedBook?.author ?? current.author,
      publisher: linkedBook?.publisher ?? current.publisher,
      statsTotalPages: current.statsTotalPages,
      displayTotalPages: current.displayTotalPages,
      displayCategoryId: current.displayCategoryId,
      category: current.category,
      coverImageUrl: linkedBook?.coverUrl ?? current.coverImageUrl,
      isbn13: isbn13,
      bookId: null,
      updatedAt: DateTime.now().toUtc(),
    );
    await _bookshelfRepository.applyLocalEdit(updated, changedFields: const {});
    developer.log(
      '[ISBN 연결] userBookId=${current.userBookId} '
      'result=SUCCESS mode=local isbn13=${isbn13 ?? 'unlinked'}',
    );
    return updated;
  }

  Future<String?> _saveLocalCover(File file) async {
    try {
      return await bookCoverImageStore.saveSelected(file.path);
    } on FileSystemException catch (error) {
      throw ApiException(
        error.message.isEmpty ? '선택한 이미지를 찾을 수 없습니다.' : error.message,
      );
    }
  }

  /// 화면이 열려 있는 동안 백그라운드 동기화가 이 책을 로컬에서 지웠을 수
  /// 있다(예: 다른 기기에서 삭제). UI는 [ApiException]만 잡아 스낵바로
  /// 보여주므로 같은 타입으로 던진다.
  Future<BookItem> _requireLocal(int userBookId) async {
    final item = await _bookshelfRepository.getById(userBookId);
    if (item == null) {
      throw const ApiException('존재하지 않거나 이미 삭제된 책입니다.');
    }
    return item;
  }

  void _checkGeneration(int generation) {
    if (BookshelfDatabase.sessionGeneration != generation) {
      throw const ApiException('로그인 상태가 변경되었습니다.');
    }
  }

  /// 책 정보 PATCH 응답(`createdAt` 없음, `updatedAt`은 있음 — api-doc)을
  /// [current]의 createdAt으로 보강해 로컬 DB에 반영한다. 응답의 `updatedAt`은
  /// 실제 서버 값이라 [BookshelfRepository.upsertLocal]에 충돌 검사
  /// 기준값으로 함께 넘긴다 — 그러지 않으면 이 책 정보 수정으로 서버의
  /// `user_book.updated_at`이 바뀐 뒤에도 로컬은 이전 기준값을 그대로 들고
  /// 있어, 다음 기록 필드 PATCH가 실제로는 최신인데도 409로 거부될 수 있다.
  /// [expectedGeneration]이 호출 시점과 달라졌으면(로그아웃 등) 로컬에
  /// 쓰지 않는다.
  Future<BookItem> _persist(
    BookItem current,
    Map<String, dynamic> data,
    int expectedGeneration,
  ) async {
    final updated = BookItem.fromDetailJson(
      data,
      createdAt: current.createdAt,
      localUserBookId: current.userBookId,
      clientRequestId: current.clientRequestId,
      createThumbnailPath: current.createThumbnailPath,
    );
    _checkGeneration(expectedGeneration);
    await _bookshelfRepository.confirmLink(
      updated,
      capturedUpdatedAt: current.updatedAt,
    );
    return _requireLocal(current.userBookId);
  }
}
