import '../../book_note/models/book_note.dart';
import '../../book_reflection/models/book_reflection.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/models/book_status.dart';
import '../../bookshelf/models/shelf_filter.dart';

/// 통합 검색 조건: 검색어 + 검색 범위(노트·독후감 포함) + 필터.
class UnifiedSearchQuery {
  const UnifiedSearchQuery({
    this.keyword = '',
    this.includeRecords = false,
    this.filter = const ShelfFilter(),
  });

  final String keyword;

  /// 검색어를 책 정보(제목·작가·출판사)뿐 아니라 내가 쓴 노트 메모·독후감
  /// 에서도 찾을지 여부. 검색 범위 옵션일 뿐 목록을 거르지는 않으므로 검색어가
  /// 비어 있으면 결과에 영향이 없다.
  final bool includeRecords;
  final ShelfFilter filter;

  bool get hasKeyword => keyword.isNotEmpty;

  /// 지금 결과가 메모·독후감 내용에 좌우되는지. 이 값이 true일 때만 기록
  /// 변경(동기화·편집)에 맞춰 결과를 다시 조회하면 된다.
  bool get searchesRecords => includeRecords && hasKeyword;

  UnifiedSearchQuery copyWith({
    String? keyword,
    bool? includeRecords,
    ShelfFilter? filter,
  }) {
    return UnifiedSearchQuery(
      keyword: keyword ?? this.keyword,
      includeRecords: includeRecords ?? this.includeRecords,
      filter: filter ?? this.filter,
    );
  }
}

/// 검색 결과 유형. 서로 섞지 않고 유형별로 나눠 보여준다.
enum UnifiedSearchResultType {
  book('책'),
  note('노트'),
  reflection('독후감');

  const UnifiedSearchResultType(this.label);

  final String label;
}

/// 노트 검색 결과 한 건 — 노트 전체가 아니라 검색어가 들어간 메모 하나.
class MemoSearchHit {
  const MemoSearchHit({
    required this.book,
    required this.note,
    required this.memo,
  });

  final BookItem book;
  final BookNote note;
  final BookNoteMemo memo;
}

/// 독후감 검색 결과 한 건.
class ReflectionSearchHit {
  const ReflectionSearchHit({required this.book, required this.reflection});

  final BookItem book;
  final BookReflection reflection;
}

/// 독서 상태 한 구역(최초 진입 목록).
class BookStatusSection {
  const BookStatusSection({required this.status, required this.books});

  final BookStatus status;
  final List<BookItem> books;
}

class UnifiedSearchResult {
  const UnifiedSearchResult({
    required this.books,
    this.memos = const [],
    this.reflections = const [],
  });

  /// 검색어가 없으면 필터에 맞는 전체 책, 있으면 검색어에 맞는 책.
  /// 어느 쪽이든 독서 상태 구역 순서·구역별 정렬을 따른다.
  final List<BookItem> books;
  final List<MemoSearchHit> memos;
  final List<ReflectionSearchHit> reflections;

  int countOf(UnifiedSearchResultType type) => switch (type) {
    UnifiedSearchResultType.book => books.length,
    UnifiedSearchResultType.note => memos.length,
    UnifiedSearchResultType.reflection => reflections.length,
  };
}
