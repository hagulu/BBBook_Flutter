import 'package:bbbook/features/book_note/models/book_note.dart';
import 'package:bbbook/features/book_reflection/models/book_reflection.dart';
import 'package:bbbook/features/bookshelf/models/book_item.dart';
import 'package:bbbook/features/bookshelf/models/book_status.dart';
import 'package:bbbook/features/unified_search/services/unified_search_service.dart';
import 'package:flutter_test/flutter_test.dart';

final _base = DateTime.utc(2026, 1, 1);

BookItem _book(
  int id, {
  required BookStatus status,
  String title = '책',
  String? author,
  String? publisher,
  DateTime? createdAt,
  DateTime? finishedAt,
}) {
  return BookItem(
    userBookId: id,
    title: title,
    author: author,
    publisher: publisher,
    status: status,
    currentPage: 0,
    isMasterpiece: false,
    rereadCount: 0,
    finishedAt: finishedAt,
    tags: const [],
    createdAt: createdAt ?? _base,
    updatedAt: _base,
  );
}

BookNote _note(int id, int userBookId) => BookNote(
  id: id,
  serverId: null,
  userBookId: userBookId,
  title: null,
  deletedAt: null,
  createdAt: _base,
  updatedAt: _base,
  isDirty: false,
);

BookNoteMemo _memo(int id, int noteId) => BookNoteMemo(
  id: id,
  serverId: null,
  clientRequestId: null,
  noteId: noteId,
  type: BookNoteMemoType.quote,
  startPage: 12,
  endPage: null,
  content: '몰입',
  imageUrl: null,
  localImagePath: null,
  isImportant: false,
  sortOrder: 0,
  deletedAt: null,
  createdAt: _base,
  updatedAt: _base,
  isDirty: false,
);

BookReflection _reflection(int id, int userBookId) => BookReflection(
  id: id,
  serverId: null,
  clientRequestId: null,
  userBookId: userBookId,
  reflectionType: 'USER_WRITTEN',
  title: '몰입에 대하여',
  contentJson: null,
  contentText: '본문',
  isPublic: false,
  isHidden: false,
  deletedAt: null,
  createdAt: _base,
  updatedAt: _base,
  isDirty: false,
);

void main() {
  group('matchBooks', () {
    final books = [
      _book(1, status: BookStatus.reading, title: 'Deep Work'),
      _book(2, status: BookStatus.finished, title: '책', author: '칼 뉴포트'),
      _book(3, status: BookStatus.wantToRead, title: '책', publisher: '민음사'),
      _book(4, status: BookStatus.stopped, title: '무관한 책'),
    ];

    test('제목·작가·출판사 중 하나라도 포함하면 찾는다(대소문자 무시)', () {
      expect(
        UnifiedSearchService.matchBooks(books, 'deep').map((b) => b.userBookId),
        [1],
      );
      expect(
        UnifiedSearchService.matchBooks(books, '뉴포트').map((b) => b.userBookId),
        [2],
      );
      expect(
        UnifiedSearchService.matchBooks(books, '민음').map((b) => b.userBookId),
        [3],
      );
    });

    test('검색어가 비어 있으면 전부 돌려준다', () {
      expect(UnifiedSearchService.matchBooks(books, ' '), books);
    });
  });

  group('groupByStatus', () {
    test('읽을 책·읽는 중·완독·읽기 중단·잠시 멈춤 순서로, 책이 있는 구역만 만든다', () {
      final sections = UnifiedSearchService.groupByStatus([
        _book(1, status: BookStatus.paused),
        _book(2, status: BookStatus.finished),
        _book(3, status: BookStatus.wantToRead),
        _book(4, status: BookStatus.stopped),
      ]);

      expect(sections.map((s) => s.status), [
        BookStatus.wantToRead,
        BookStatus.finished,
        BookStatus.stopped,
        BookStatus.paused,
      ]);
    });

    test('읽을 책은 담은 순, 완독은 완독일 최신순(날짜 없는 책은 뒤), 나머지는 받은 순서', () {
      final sections = UnifiedSearchService.groupByStatus([
        _book(
          10,
          status: BookStatus.wantToRead,
          createdAt: _base.add(const Duration(days: 2)),
        ),
        _book(11, status: BookStatus.wantToRead, createdAt: _base),
        _book(20, status: BookStatus.finished),
        _book(
          21,
          status: BookStatus.finished,
          finishedAt: DateTime.utc(2026, 3, 1),
        ),
        _book(
          22,
          status: BookStatus.finished,
          finishedAt: DateTime.utc(2026, 5, 1),
        ),
        _book(31, status: BookStatus.reading),
        _book(30, status: BookStatus.reading),
      ]);

      final byStatus = {
        for (final s in sections) s.status: s.books.map((b) => b.userBookId),
      };
      expect(byStatus[BookStatus.wantToRead], [11, 10]);
      expect(byStatus[BookStatus.finished], [22, 21, 20]);
      expect(byStatus[BookStatus.reading], [31, 30]);
    });
  });

  group('buildResult', () {
    test('책 결과는 검색어로 거르고 독서 상태 구역 순서로 편다', () {
      final result = UnifiedSearchService.buildResult(
        books: [
          _book(1, status: BookStatus.finished, title: '몰입'),
          _book(2, status: BookStatus.wantToRead, title: '몰입 확장판'),
          _book(3, status: BookStatus.reading, title: '다른 책'),
        ],
        keyword: '몰입',
      );

      expect(result.books.map((b) => b.userBookId), [2, 1]);
      expect(result.memos, isEmpty);
      expect(result.reflections, isEmpty);
    });

    test('노트·독후감은 필터를 통과한 책의 기록만 남기고 책 정보를 붙인다', () {
      // 책 2는 필터에서 빠진 책(목록에 없음)이다.
      final result = UnifiedSearchService.buildResult(
        books: [_book(1, status: BookStatus.reading, title: '다른 제목')],
        keyword: '몰입',
        memos: [
          (note: _note(100, 1), memo: _memo(1000, 100)),
          (note: _note(200, 2), memo: _memo(2000, 200)),
        ],
        reflections: [_reflection(500, 1), _reflection(600, 2)],
      );

      // 책 제목은 검색어와 안 맞아도 기록 결과는 그 책 정보와 함께 나온다.
      expect(result.books, isEmpty);
      expect(result.memos.map((h) => h.memo.id), [1000]);
      expect(result.memos.single.book.userBookId, 1);
      expect(result.reflections.map((h) => h.reflection.id), [500]);
    });
  });
}
