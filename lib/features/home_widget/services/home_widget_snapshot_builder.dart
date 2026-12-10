import '../../../core/utils/author_display.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/models/book_status.dart';
import '../models/home_widget_snapshot.dart';

/// 홈 화면 위젯에 보일 책 목록을 만드는 순수 로직.
///
/// - 독서 중(`READING`)인 책만 담는다(잠시 멈춤·완독 등은 빠진다).
/// - 순서는 [books]를 그대로 따른다 — 책장 읽는 중 탭과 같은 최근 수정순
///   (`BookshelfRepository.getReadingTab`)이라 맨 앞이 가장 최근에 수정한 책이다.
List<HomeWidgetBook> buildHomeWidgetBooks({
  required List<BookItem> books,
  required Map<int, String> coverFileNames,
}) {
  return [
    for (final book in books)
      if (book.status == BookStatus.reading)
        HomeWidgetBook(
          userBookId: book.userBookId,
          title: book.title,
          author: book.author.displayedAuthorOrNull,
          pageLabel: homeWidgetPageLabel(book),
          percent: homeWidgetPercent(book),
          canRecordPage: (book.progressUpperBound ?? 0) > 0,
          coverFileName: coverFileNames[book.userBookId],
        ),
  ];
}

/// 진행 문구. 전체 쪽수를 알면 `현재 / 전체쪽`, 모르면 현재 쪽만 보인다.
/// 오디오북은 쪽 대신 진행률(%)을 쓰므로 유형 이름만 두고 %는 따로 보인다.
String? homeWidgetPageLabel(BookItem book) {
  if (book.isAudioBook) return '오디오북';
  final total = book.effectiveTotalPages;
  if (total != null && total > 0) return '${book.currentPage} / $total쪽';
  if (book.currentPage > 0) return '${book.currentPage}쪽';
  return null;
}

/// 진행률(0~100). 전체 쪽수를 모르면 null — 위젯이 진행률과 바를 숨긴다.
int? homeWidgetPercent(BookItem book) {
  final ratio = book.progressRatio;
  if (ratio == null) return null;
  return (ratio * 100).round().clamp(0, 100);
}
