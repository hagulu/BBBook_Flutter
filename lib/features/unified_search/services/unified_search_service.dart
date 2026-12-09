import '../../../core/utils/search_match.dart';
import '../../book_note/models/book_note.dart';
import '../../book_reflection/models/book_reflection.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/models/book_status.dart';
import '../models/unified_search.dart';

/// 통합 검색의 순수 로직(책 매칭·상태별 구역·정렬, 기록 결과 조립).
/// DB 조회는 호출부가 하고 여기서는 받은 목록만 다룬다.
abstract final class UnifiedSearchService {
  /// 최초 진입 목록의 구역 순서.
  static const statusSectionOrder = [
    BookStatus.wantToRead,
    BookStatus.reading,
    BookStatus.finished,
    BookStatus.stopped,
    BookStatus.paused,
  ];

  /// 제목·작가·출판사 중 하나라도 [keyword]를 포함하는 책. 검색어가
  /// 비어 있으면 전부.
  static List<BookItem> matchBooks(List<BookItem> books, String keyword) {
    if (keyword.trim().isEmpty) return books;
    return [
      for (final book in books)
        if (containsSearchQuery(book.title, keyword) ||
            containsSearchQuery(book.author, keyword) ||
            containsSearchQuery(book.publisher, keyword))
          book,
    ];
  }

  /// [statusSectionOrder] 순서의 독서 상태 구역(책이 있는 구역만). 구역 안
  /// 순서는 책장 탭과 같다: 읽을 책은 담은 순, 완독은 완독일 최신순, 나머지는
  /// 받은 순서(최근 등록순) 그대로.
  static List<BookStatusSection> groupByStatus(List<BookItem> books) {
    final byStatus = <BookStatus, List<BookItem>>{};
    for (final book in books) {
      byStatus.putIfAbsent(book.status, () => []).add(book);
    }
    return [
      for (final status in statusSectionOrder)
        if (byStatus[status] case final items?)
          BookStatusSection(status: status, books: _sorted(status, items)),
    ];
  }

  /// [groupByStatus] 순서를 한 줄로 편 목록(검색 결과의 책 목록).
  static List<BookItem> orderByStatus(List<BookItem> books) => [
    for (final section in groupByStatus(books)) ...section.books,
  ];

  /// 검색어·필터를 적용한 최종 결과. 노트·독후감은 [books](필터를 통과한
  /// 책장 책 — 검색어와 무관) 중 하나에 속한 것만 남겨, 필터와 검색어를
  /// 함께 적용하고 책장에서 사라진 책의 기록은 내보내지 않는다.
  static UnifiedSearchResult buildResult({
    required List<BookItem> books,
    required String keyword,
    List<({BookNote note, BookNoteMemo memo})> memos = const [],
    List<BookReflection> reflections = const [],
  }) {
    final booksById = {for (final book in books) book.userBookId: book};
    return UnifiedSearchResult(
      books: orderByStatus(matchBooks(books, keyword)),
      memos: [
        for (final hit in memos)
          if (booksById[hit.note.userBookId] case final book?)
            MemoSearchHit(book: book, note: hit.note, memo: hit.memo),
      ],
      reflections: [
        for (final reflection in reflections)
          if (booksById[reflection.userBookId] case final book?)
            ReflectionSearchHit(book: book, reflection: reflection),
      ],
    );
  }

  static List<BookItem> _sorted(BookStatus status, List<BookItem> items) {
    switch (status) {
      case BookStatus.wantToRead:
        // 책장 읽을 책 탭과 같은 기준(BookshelfDao.getGrid).
        return [...items]..sort((a, b) {
          final byCreated = a.createdAt.compareTo(b.createdAt);
          if (byCreated != 0) return byCreated;
          return (a.serverId ?? a.userBookId).compareTo(
            b.serverId ?? b.userBookId,
          );
        });
      case BookStatus.finished:
        // 완독일 최신순, 완독일이 없는 책은 맨 뒤(완독 탭과 같은 기준).
        return [...items]..sort((a, b) {
          final aAt = a.finishedAt;
          final bAt = b.finishedAt;
          if (aAt != null && bAt != null) {
            final byFinished = bAt.compareTo(aAt);
            if (byFinished != 0) return byFinished;
          } else if (aAt != null) {
            return -1;
          } else if (bAt != null) {
            return 1;
          }
          return b.userBookId.compareTo(a.userBookId);
        });
      case BookStatus.reading:
      case BookStatus.paused:
      case BookStatus.stopped:
        return items;
    }
  }
}
