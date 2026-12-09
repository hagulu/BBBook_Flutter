import 'book_status.dart';

/// 책장 책 필터(통합 검색 필터 시트). 모두 로컬 DB 쿼리 조건으로 변환된다.
///
/// 검색어·검색 범위(노트·독후감 포함)는 필터 기준이 아니라 별도 검색이라
/// 여기에 두지 않는다(`UnifiedSearchQuery` 참고).
class ShelfFilter {
  const ShelfFilter({
    this.statuses = const {},
    this.categories = const {},
    this.tagIds = const {},
    this.masterpieceOnly = false,
    this.difficulty,
  });

  /// 비어 있으면 모든 독서 상태. 여러 개를 고르면 "그 중 하나라도"(OR).
  final Set<BookStatus> statuses;

  /// 책 하나당 카테고리는 하나뿐이지만, 필터에서는 여러 카테고리를 선택해
  /// "그 중 하나라도 해당"(OR)으로 걸러낼 수 있다.
  final Set<String> categories;
  final Set<int> tagIds;
  final bool masterpieceOnly;
  final String? difficulty;

  bool get isEmpty => activeCount == 0;

  /// 필터 버튼 배지/초기화 버튼이 보는 활성 기준 개수.
  int get activeCount =>
      (statuses.isNotEmpty ? 1 : 0) +
      (categories.isNotEmpty ? 1 : 0) +
      (tagIds.isNotEmpty ? 1 : 0) +
      (masterpieceOnly ? 1 : 0) +
      (difficulty != null ? 1 : 0);

  ShelfFilter copyWith({
    Set<BookStatus>? statuses,
    Set<String>? categories,
    Set<int>? tagIds,
    bool? masterpieceOnly,
    String? difficulty,
    bool clearDifficulty = false,
  }) {
    return ShelfFilter(
      statuses: statuses ?? this.statuses,
      categories: categories ?? this.categories,
      tagIds: tagIds ?? this.tagIds,
      masterpieceOnly: masterpieceOnly ?? this.masterpieceOnly,
      difficulty: clearDifficulty ? null : (difficulty ?? this.difficulty),
    );
  }
}
