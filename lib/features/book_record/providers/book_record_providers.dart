import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/patch_field.dart';
import '../../auth/providers/auth_providers.dart';
import '../../book_detail/providers/book_detail_providers.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/models/book_status.dart';
import '../../bookshelf/models/book_tag.dart';
import '../../bookshelf/models/record_patch.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../../book_search/models/book_search_item.dart';
import '../../tag/providers/tag_providers.dart';
import '../data/book_record_api.dart';
import '../data/book_record_repository.dart';

final bookRecordApiProvider = Provider<BookRecordApi>((ref) {
  return BookRecordApi(apiClient: ref.watch(apiClientProvider));
});

final bookRecordRepositoryProvider = Provider<BookRecordRepository>((ref) {
  return BookRecordRepository(
    api: ref.watch(bookRecordApiProvider),
    bookshelfRepository: ref.watch(bookshelfRepositoryProvider),
    tagRepository: ref.watch(tagRepositoryProvider),
    catalogApi: ref.watch(bookDetailApiProvider),
  );
});

/// 이 책에 노트·독후감을 새로 쓸 수 있는지. 읽고 싶음은 아직 읽기 전이라 새로
/// 쓰지 않는다(읽고 싶음으로 되돌린 책에 이미 있는 기록은 계속 보인다). 책을
/// 아직 모르면(로딩·삭제됨) false다. 상세 화면과 전체 목록 화면이 같은 기준을
/// 쓰도록 책 상태를 구독해 계산한다 — 목록이 열린 동안 다른 기기에서 상태가
/// 바뀌어도 쓰기 버튼이 따라간다.
final canWriteRecordsProvider = Provider.autoDispose.family<bool, int>((
  ref,
  userBookId,
) {
  final book = ref.watch(bookRecordControllerProvider(userBookId)).valueOrNull;
  return book != null && book.status != BookStatus.wantToRead;
});

/// 책 기록 상세 화면의 단일 책 상태. 로컬 DB 조회로 시작한다. [updateRecord]와
/// [addTag]/[removeTag]는 로컬 우선(즉시 반영, 서버 반영은 뒤에서 조용히
/// 재시도)이라 로딩 상태나 에러를 노출하지 않고, 그 외
/// [updateBookInfo]/[deleteBook]은 서버 PATCH 성공 → 로컬 반영까지 끝난
/// 뒤에만 상태를 갱신하며 실패하면 이전 상태로 되돌리고 예외를 다시 던져
/// 화면이 에러를 처리하게 한다.
///
/// `autoDispose` family: 화면을 벗어나 아무도 watch하지 않으면 즉시 폐기된다.
/// 그러지 않으면 한 번 열어본 책마다 컨트롤러가 앱 종료까지 살아남아, 다시
/// 들어갔을 때 그사이 다른 곳에서 바뀐 로컬 데이터 대신 오래된 캐시를 보여줄
/// 수 있고, 로그아웃 후에도 이전 계정의 책 데이터가 메모리에 남는다.
class BookRecordController
    extends AutoDisposeFamilyAsyncNotifier<BookItem?, int> {
  late BookRecordRepository _repository;

  /// [updateRecord] 연속 호출을 순서대로 실행시키는 체인. 각 호출은 이전
  /// 호출이 로컬 반영까지 끝난 뒤에만 시작된다.
  Future<void> _editChain = Future.value();

  /// 이 화면 진입에서 카탈로그 자동 보완을 이미 요청한 ISBN. 컨트롤러는 화면
  /// 진입마다 새로 만들어지고(autoDispose) 동기화로 build()가 다시 돌아도
  /// 유지되므로, 같은 ISBN은 진입당 한 번만 요청한다.
  final _catalogRequestedIsbns = <String>{};

  /// build() 재실행(동기화)에도 ref.onDispose가 불리므로, 완전히 폐기됐는지는
  /// build마다 다시 세운다.
  var _alive = false;

  @override
  FutureOr<BookItem?> build(int userBookId) async {
    _alive = true;
    ref.onDispose(() => _alive = false);
    // externalSyncVersionProvider만 watch한다(bookshelfSyncVersionProvider는
    // 이 컨트롤러 자신의 저장으로도 올라가므로 watch하면 저장할 때마다
    // build()가 다시 실행돼 로딩 오버레이가 불필요하게 깜빡인다). 이
    // 신호는 BookshelfSyncController의 실제 동기화가 로컬 DB를 바꿨을
    // 때만 올라가므로, 화면이 열려 있는 동안 다른 기기에서 이 책이
    // 바뀌어도 다시 읽어와 반영한다.
    ref.watch(externalSyncVersionProvider);
    _repository = ref.watch(bookRecordRepositoryProvider);
    final item = await _repository.getLocal(userBookId);
    final isbn13 = item?.isbn13;
    // 조회하는 사이 화면을 닫았으면 요청을 시작하지 않는다.
    if (_alive && isbn13 != null && _catalogRequestedIsbns.add(isbn13)) {
      unawaited(_autofillFromCatalog(isbn13));
    }
    return item;
  }

  /// 저장 모드에 따라 카탈로그 자동 보완을 나눈다. 로컬 저장은 앱이 카탈로그를
  /// 직접 조회해 채우고, 서버 저장은 서버가 채우게 한 뒤 동기화로 받는다.
  /// 두 분기 모두 요청 직전에 저장 모드를 다시 확인한다.
  Future<void> _autofillFromCatalog(String isbn13) async {
    final isLocal = await _repository.isLocalStorage().catchError(
      (Object _) => true,
    );
    if (!_alive) return;
    if (isLocal) {
      await _fillMissingFromCatalog(isbn13);
    } else {
      await _requestServerCatalogFill(isbn13);
    }
  }

  /// 서버 저장 모드: 상세 조회로 서버가 빈 값을 채우게 하고, 반영은 기존
  /// 동기화 경로로만 받는다. 동기화가 로컬 DB를 바꾸면
  /// externalSyncVersionProvider가 올라 build()가 다시 읽어 화면을 갱신한다
  /// (같은 ISBN은 [_catalogRequestedIsbns]에 있어 다시 요청하지 않는다).
  /// 실패는 조용히 무시한다.
  Future<void> _requestServerCatalogFill(String isbn13) async {
    try {
      final requested = await _repository.requestServerCatalogFill(
        arg,
        isbn13: isbn13,
      );
      if (requested == null || !_alive) return;
      final syncController = ref.read(bookshelfSyncControllerProvider.notifier);
      // 서버가 아무것도 채우지 않았으면(마지막으로 반영한 서버 시각보다
      // 새롭지 않음) 받을 변경이 없으니 동기화하지 않는다. 조회 전에 시작된
      // 동기화에 합류하면 서버가 채운 변경을 못 받았을 수 있어 최대 두 번까지
      // 시도한다. 그사이 로그아웃했으면(세션 세대 변경) 시작하지 않는다.
      for (var attempt = 0; attempt < 2; attempt++) {
        final needsSync = await _repository.needsSyncAfterServerFill(
          arg,
          serverUpdatedAt: requested.serverUpdatedAt,
          generation: requested.generation,
        );
        if (!needsSync || !_alive) return;
        await syncController.syncNow();
        if (!_alive) return;
      }
    } catch (error) {
      developer.log(
        '[카탈로그 자동 보완] userBookId=$arg result=FAIL '
        'reason=server_fill_sync_failed exception=${error.runtimeType}',
      );
    }
  }

  /// 로컬 저장 모드: 비어 있는 서지 정보를 뒤에서 조용히 채운다(판단은
  /// [BookRecordRepository.fetchCatalogForAutofill]). 실패해도 알리지 않는다.
  /// 조회는 편집을 막지 않게 체인 밖에서 하고, 로컬 반영은 [_editChain]에
  /// 넣는다. 반영은 DAO 트랜잭션에서 빈 컬럼만 갱신하므로 체인 밖 편집
  /// (책 정보·출처·ISBN)과 겹쳐도 사용자 값을 덮어쓰지 않는다.
  /// [isbn13]은 build에서 읽어 중복 방지에 기록한 ISBN으로, 실제 요청도 이
  /// 값으로만 한다(그새 다른 ISBN으로 바뀌었으면 요청하지 않는다).
  Future<void> _fillMissingFromCatalog(String isbn13) async {
    final fetched = await _repository
        .fetchCatalogForAutofill(arg, isbn13: isbn13)
        .catchError((Object _) => null);
    if (fetched == null || !_alive) return;
    final chained = _editChain
        .then((_) async {
          if (!_alive) return;
          final updated = await _repository.applyCatalogAutofill(
            arg,
            isbn13: isbn13,
            detail: fetched.detail,
            generation: fetched.generation,
          );
          if (updated == null || !_alive) return;
          state = AsyncValue.data(updated);
          ref.read(bookshelfSyncVersionProvider.notifier).state++;
        })
        .catchError((_, _) {});
    _editChain = chained;
    await chained;
  }

  /// 상태/진행률/평점 등 기본 기록 필드 수정(`PATCH /api/me/books/:userBookId`).
  /// 로컬에 즉시 반영하고 서버 반영은 [BookRecordRepository]가 뒤에서 조용히
  /// 시도한다 — 성공·실패와 무관하게 로딩 상태를 세우거나 예외를 던지지
  /// 않는다(실패하면 dirty로 남아 다음 동기화 때 일괄 재시도됨).
  ///
  /// [patch]에 담기지 않은 필드는 서버 요청에서도 빠져 기존 값이 유지되고,
  /// `PatchField.clear()`로 담은 필드만 명시적 `null`(삭제)로 나간다
  /// ([RecordPatch] 참고).
  ///
  /// 같은 책에 대한 연속 호출은 [_editChain]으로 순서를 강제한다 — 그러지
  /// 않으면 겹치는 호출의 로컬 read-modify-write(현재 값 조회 → 병합 →
  /// 저장)가 서로의 수정을 덮어쓸 수 있다.
  Future<void> updateRecord(RecordPatch patch) {
    final chained = _editChain
        .then((_) => _applyRecordEdit(patch))
        // 체인에 쌓인 Future가 에러로 완료되면 그 뒤에 이어붙는 .then들이
        // 전부 건너뛰어지며 에러가 그대로 전파된다 — 여기서 삼켜 체인이
        // 끊기지 않게 한다(어차피 이 메서드는 에러를 밖으로 보고하지 않음).
        .catchError((_, _) {});
    _editChain = chained;
    return chained;
  }

  Future<void> _applyRecordEdit(RecordPatch patch) async {
    final updated = await _repository.updateRecord(arg, patch);
    if (updated != null) {
      state = AsyncValue.data(updated);
      ref.read(bookshelfSyncVersionProvider.notifier).state++;
      // 이 patch가 독서 상태를 바꿨을 때만 책장 탭 이동 신호를 올린다 —
      // 진행률 등 다른 필드만 바뀐 저장까지 매번 신호를 올리면 책장으로
      // 돌아갈 때마다 불필요하게 탭이 다시 계산된다.
      if (patch.status != null) {
        ref.read(lastBookStatusChangeProvider.notifier).state = updated.status;
      }
    }
  }

  Future<BookItem> updateBookInfo({
    required String title,
    String? author,
    String? publisher,
    int? statsTotalPages,
    int? displayTotalPages,
    int? categoryId,
    String? coverImageUrl,
    File? thumbnailFile,
    bool removeThumbnail = false,
  }) {
    return _mutate(
      () => _repository.updateBookInfo(
        arg,
        title: title,
        author: author,
        publisher: publisher,
        statsTotalPages: statsTotalPages,
        displayTotalPages: displayTotalPages,
        categoryId: categoryId,
        coverImageUrl: coverImageUrl,
        thumbnailFile: thumbnailFile,
        removeThumbnail: removeThumbnail,
      ),
    );
  }

  /// 출처(sourceType/platformName)를 저장하고, [displayTotalPages]가 있으면
  /// 전자책 쪽수 override까지 함께 저장한다(정리는
  /// [BookRecordRepository.updateSourceType] 참고).
  ///
  /// [_mutate]를 그대로 쓰지 않는다 — [displayTotalPages]가 있을 때는 서버
  /// 요청이 두 단계([BookRecordRepository.updateSourceType] 문서 참고)라
  /// 첫 단계(출처)만 성공하고 두 번째(쪽수)가 실패할 수 있는데,
  /// `_mutate`는 예외가 나면 무조건 작업 전 상태로 되돌린다. 그러면 이미
  /// 서버·로컬 DB에 반영된 첫 단계 결과가 화면에서만 사라져 DB와 어긋난다.
  /// 여기서는 [SourceTypeUpdateResult.item]으로 항상 상태를 갱신한 뒤에만
  /// [SourceTypeUpdateResult.error]를 던져, 부분 성공이 화면에도 그대로
  /// 남게 한다.
  Future<BookItem> updateSourceType({
    required String sourceType,
    required PatchField<String>? platformName,
    PatchField<int>? displayTotalPages,
  }) async {
    if (_isMutating) {
      throw const ApiException('저장 중입니다. 잠시 후 다시 시도해 주세요.');
    }
    _isMutating = true;
    state = const AsyncValue<BookItem?>.loading().copyWithPrevious(state);
    try {
      final result = await _repository.updateSourceType(
        arg,
        sourceType: sourceType,
        platformName: platformName,
        displayTotalPages: displayTotalPages,
      );
      state = AsyncValue.data(result.item);
      ref.read(bookshelfSyncVersionProvider.notifier).state++;
      final error = result.error;
      if (error != null) throw error;
      return result.item;
    } finally {
      _isMutating = false;
    }
  }

  /// ISBN 연결/재연결/연결 해제. [isbn13]이 null이면 연결 해제다. 호출부
  /// (책 정보 수정 팝업)가 응답의 최신 display 필드로 입력창을 즉시 다시
  /// 채울 수 있도록 갱신된 [BookItem]을 그대로 반환한다.
  ///
  /// [linkedBook]은 검색에서 고른 책의 표시 정보다. 서버 저장 모드에서는
  /// 연결 응답이 같은 정보를 돌려주므로 쓰이지 않지만, 로컬 저장 모드에서는
  /// 이 값이 없으면 제목·표지를 갱신할 방법이 없다.
  Future<BookItem> linkBook({
    required String? isbn13,
    BookSearchItem? linkedBook,
  }) {
    return _mutate(
      () => _repository.linkBook(arg, isbn13: isbn13, linkedBook: linkedBook),
    );
  }

  Future<BookItem> addTag(String name) =>
      _mutate(() => _repository.addTag(arg, name));

  /// 태그 삭제는 다른 필드 수정과 달리 로딩 상태를 거치지 않고 칩을 화면에서
  /// 즉시 지운 뒤(낙관적 삭제) 서버 응답을 기다린다 — 실패하면 [previous]로
  /// 되돌린다. `state.isLoading`을 세우지 않으므로 [_mutate]/[deleteBook]과의
  /// 동시성 가드는 [_isMutating] 플래그로 별도 관리한다.
  Future<void> removeTag(int tagId) async {
    if (_isMutating) {
      throw const ApiException('저장 중입니다. 잠시 후 다시 시도해 주세요.');
    }
    final current = state.value;
    if (current == null) {
      throw const ApiException('존재하지 않거나 이미 삭제된 책입니다.');
    }
    final previous = state;
    _isMutating = true;
    state = AsyncValue.data(
      current.copyWithTags(
        current.tags.where((t) => t.id != tagId).toList(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    try {
      final updated = await _repository.removeTag(arg, tagId);
      state = AsyncValue.data(updated);
      ref.read(bookshelfSyncVersionProvider.notifier).state++;
    } catch (e, st) {
      state = previous;
      Error.throwWithStackTrace(e, st);
    } finally {
      _isMutating = false;
    }
  }

  /// 성공하면 로컬 행도 함께 삭제되고 상태는 null이 된다. 화면은 성공 후
  /// 이전 화면으로 pop해야 한다(이 컨트롤러는 네비게이션을 하지 않는다).
  ///
  /// 다른 수정이 아직 진행 중이면(`state.isLoading` 또는 [_isMutating]) 예외를
  /// 던져 거부한다 — 그러지 않으면 PATCH/낙관적 삭제가 서버에 반영되기 전에
  /// DELETE가 로컬 행을 지우고, 뒤늦게 도착한 응답이 그 행을 다시 로컬에
  /// 살려낼 수 있다. 호출부는 전부 [ApiException]을 잡아 스낵바/인라인
  /// 에러로 보여주므로, 조용히 return하면 "저장된 것처럼 보이지만 실제로는
  /// 무시된" 상태가 된다 — 반드시 던져야 한다.
  Future<void> deleteBook() async {
    if (_isMutating) {
      throw const ApiException('저장 중입니다. 잠시 후 다시 시도해 주세요.');
    }
    final previous = state;
    _isMutating = true;
    state = const AsyncValue<BookItem?>.loading().copyWithPrevious(state);
    try {
      await _repository.deleteBook(arg);
      state = const AsyncValue.data(null);
      ref.read(bookshelfSyncVersionProvider.notifier).state++;
    } catch (e, st) {
      state = previous;
      Error.throwWithStackTrace(e, st);
    } finally {
      _isMutating = false;
    }
  }

  /// 같은 컨트롤러에서 수정이 겹치는 것을 막는다([deleteBook]과 동일한 이유
  /// — 진행 중인 PATCH와 또 다른 PATCH/DELETE가 응답 순서 역전으로 서로의
  /// 결과를 덮어쓰는 것을 방지). 조용히 무시하지 않고 던지는 이유도 동일하다.
  ///
  /// 가드는 [_isMutating]만 본다(`state.isLoading`은 보지 않는다) — 이
  /// 컨트롤러를 지켜보는 화면 없이(예: 완독 목록의 ISBN 일괄 연결 배너처럼
  /// `book_record_screen.dart`를 거치지 않는 경로) `ref.read`로 막 만들어진
  /// 인스턴스는 자기 초기 [build]가 아직 로컬 DB를 읽는 중이라
  /// `state.isLoading`이 true다. 그걸 "이미 저장 중"으로 오인하면, 이
  /// 컨트롤러의 첫 변이 요청부터 실제로는 아무 충돌도 없는데 "저장
  /// 중입니다"로 잘못 거부된다.
  Future<BookItem> _mutate(Future<BookItem> Function() action) async {
    if (_isMutating) {
      throw const ApiException('저장 중입니다. 잠시 후 다시 시도해 주세요.');
    }
    final previous = state;
    _isMutating = true;
    state = const AsyncValue<BookItem?>.loading().copyWithPrevious(state);
    try {
      final updated = await action();
      state = AsyncValue.data(updated);
      ref.read(bookshelfSyncVersionProvider.notifier).state++;
      return updated;
    } catch (e, st) {
      state = previous;
      Error.throwWithStackTrace(e, st);
    } finally {
      _isMutating = false;
    }
  }

  /// 진행 중인 변이(각 메서드가 값을 채워 넣음)를 표시하는 플래그. 초기
  /// [build]가 아직 안 끝나 `state.isLoading`이 true인 것과 "지금 이
  /// 컨트롤러가 저장 중"인 것을 구분하기 위해 별도로 관리한다(위 [_mutate]
  /// 문서 참고).
  bool _isMutating = false;
}

final bookRecordControllerProvider = AsyncNotifierProvider.autoDispose
    .family<BookRecordController, BookItem?, int>(BookRecordController.new);

/// 태그 입력창 자동완성 제안(내 전체 태그).
final tagSuggestionsProvider = FutureProvider.autoDispose<List<BookTag>>((ref) {
  return ref.watch(bookRecordRepositoryProvider).getTagSuggestions();
});

/// 전자책/오디오북 플랫폼 선택 목록(정적 데이터, 자주 바뀌지 않음).
final platformOptionsProvider =
    FutureProvider.autoDispose<Map<String, List<String>>>((ref) {
      return ref.watch(bookRecordRepositoryProvider).getPlatformOptions();
    });
