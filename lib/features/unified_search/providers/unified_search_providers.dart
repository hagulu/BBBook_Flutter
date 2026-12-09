import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_access_providers.dart';
import '../../book_note/providers/book_note_providers.dart';
import '../../book_reflection/providers/book_reflection_providers.dart';
import '../../bookshelf/models/book_status.dart';
import '../../bookshelf/models/shelf_filter.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../models/unified_search.dart';
import '../services/unified_search_service.dart';

/// 통합 검색 조건. 화면을 닫으면(구독자가 없어지면) 검색어·필터가 초기화된다.
class UnifiedSearchQueryNotifier
    extends AutoDisposeNotifier<UnifiedSearchQuery> {
  @override
  UnifiedSearchQuery build() => const UnifiedSearchQuery();

  void setKeyword(String keyword) => state = state.copyWith(keyword: keyword);

  void setIncludeRecords(bool value) =>
      state = state.copyWith(includeRecords: value);

  void _updateFilter(ShelfFilter Function(ShelfFilter filter) update) =>
      state = state.copyWith(filter: update(state.filter));

  void toggleStatus(BookStatus status) => _updateFilter(
    (filter) => filter.copyWith(statuses: _toggled(filter.statuses, status)),
  );

  void clearStatuses() =>
      _updateFilter((filter) => filter.copyWith(statuses: const {}));

  void toggleCategory(String category) => _updateFilter(
    (filter) =>
        filter.copyWith(categories: _toggled(filter.categories, category)),
  );

  void clearCategories() =>
      _updateFilter((filter) => filter.copyWith(categories: const {}));

  void toggleTag(int tagId) => _updateFilter(
    (filter) => filter.copyWith(tagIds: _toggled(filter.tagIds, tagId)),
  );

  void setMasterpieceOnly(bool value) =>
      _updateFilter((filter) => filter.copyWith(masterpieceOnly: value));

  void setDifficulty(String? difficulty) => _updateFilter(
    (filter) => filter.copyWith(
      difficulty: difficulty,
      clearDifficulty: difficulty == null,
    ),
  );

  /// 필터 시트의 "초기화" — 검색어·검색 범위는 필터 기준이 아니므로 그대로 둔다.
  void resetFilter() => state = state.copyWith(filter: const ShelfFilter());

  static Set<T> _toggled<T>(Set<T> values, T value) {
    final next = Set<T>.from(values);
    if (!next.remove(value)) next.add(value);
    return next;
  }
}

final unifiedSearchQueryProvider =
    NotifierProvider.autoDispose<
      UnifiedSearchQueryNotifier,
      UnifiedSearchQuery
    >(UnifiedSearchQueryNotifier.new);

/// 통합 검색 결과. 모두 이 기기 로컬 DB의 내 책장·내 기록만 조회한다(외부
/// 도서 검색 없음). 노트·독후감은 지금 기록 소유자([recordOwnerIdProvider])의
/// 것만, 검색어가 있고 "노트·독후감 포함"이 켜졌을 때만 찾는다.
final unifiedSearchResultProvider =
    FutureProvider.autoDispose<UnifiedSearchResult>((ref) async {
      ref.watch(bookshelfSyncVersionProvider);
      final query = ref.watch(unifiedSearchQueryProvider);
      final ownerUserId = ref.watch(recordOwnerIdProvider);
      final searchesRecords = query.searchesRecords && ownerUserId != null;
      if (searchesRecords) {
        // 메모·독후감은 책장 동기화 버전과 별개로 바뀐다(기록 동기화, 다른
        // 화면에서의 저장·삭제 등).
        ref.watch(bookNoteSyncVersionProvider);
        ref.watch(bookReflectionSyncVersionProvider);
      }
      final bookshelfRepository = ref.watch(bookshelfRepositoryProvider);
      final noteRepository = ref.watch(bookNoteRepositoryProvider);
      final reflectionRepository = ref.watch(bookReflectionRepositoryProvider);

      final books = await bookshelfRepository.searchBooks(query.filter);
      if (!searchesRecords) {
        return UnifiedSearchService.buildResult(
          books: books,
          keyword: query.keyword,
        );
      }
      final (memos, reflections) = await (
        noteRepository.searchMemos(
          ownerUserId: ownerUserId,
          keyword: query.keyword,
        ),
        reflectionRepository.searchByKeyword(
          ownerUserId: ownerUserId,
          keyword: query.keyword,
        ),
      ).wait;
      return UnifiedSearchService.buildResult(
        books: books,
        keyword: query.keyword,
        memos: memos,
        reflections: reflections,
      );
    });
