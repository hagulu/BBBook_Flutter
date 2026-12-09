import 'dart:io';

import 'package:bbbook/features/book_note/data/book_note_dao.dart';
import 'package:bbbook/features/book_note/models/book_note.dart';
import 'package:bbbook/features/book_reflection/data/book_reflection_dao.dart';
import 'package:bbbook/features/book_reflection/models/book_reflection.dart';
import 'package:bbbook/features/bookshelf/data/bookshelf_dao.dart';
import 'package:bbbook/features/bookshelf/data/bookshelf_database.dart';
import 'package:bbbook/features/bookshelf/models/book_item.dart';
import 'package:bbbook/features/bookshelf/models/book_status.dart';
import 'package:bbbook/features/bookshelf/models/shelf_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 통합 검색이 쓰는 로컬 조회(책 필터·메모 검색·독후감 검색).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const bookDao = BookshelfDao();
  const noteDao = BookNoteDao();
  const reflectionDao = BookReflectionDao();
  const owner = 7;
  const otherOwner = 8;
  final now = DateTime.utc(2026, 12, 1);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final databaseDirectory = await Directory.systemTemp.createTemp(
      'bookshelf_test',
    );
    await databaseFactory.setDatabasesPath(databaseDirectory.path);
    final databasePath = path.join(databaseDirectory.path, 'bookshelf.db');
    await databaseFactory.deleteDatabase(databasePath);
    await BookshelfDatabase.instance();
  });

  setUp(() async {
    final db = await BookshelfDatabase.instance();
    await db.transaction((txn) async {
      await txn.delete('book_note_memo');
      await txn.delete('book_note');
      await txn.delete('book_reflection');
      await txn.delete('user_book_tag_map');
      await txn.delete('tag');
      await txn.delete('user_book');
      await txn.delete('sync_meta');
    });
  });

  Future<void> addBook(
    int id,
    BookStatus status, {
    String? category,
    bool masterpiece = false,
  }) {
    return bookDao.upsertOne(
      BookItem(
        userBookId: id,
        serverId: id,
        title: '책 $id',
        category: category,
        status: status,
        currentPage: 0,
        isMasterpiece: masterpiece,
        rereadCount: 0,
        tags: const [],
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<BookNoteMemo> addMemo(int ownerUserId, int userBookId, String text) {
    return noteDao
        .createNote(
          ownerUserId: ownerUserId,
          userBookId: userBookId,
          title: null,
        )
        .then(
          (note) => noteDao.createNoteMemo(
            ownerUserId: ownerUserId,
            userBookId: userBookId,
            noteId: note.id,
            draft: BookNoteMemoDraft(
              type: BookNoteMemoType.thought,
              content: text,
            ),
            localImagePath: null,
          ),
        );
  }

  Future<BookReflection> addReflection(
    int ownerUserId,
    int userBookId, {
    required String title,
    required String body,
  }) {
    return reflectionDao.createLocal(
      ownerUserId: ownerUserId,
      userBookId: userBookId,
      draft: BookReflectionDraft(
        title: title,
        contentJson: const {'ops': []},
        contentText: body,
        isPublic: false,
      ),
    );
  }

  group('searchBooks', () {
    test('독서 상태를 여러 개 고르면 그 중 하나라도 해당하는 책, 비우면 모든 상태', () async {
      await addBook(1, BookStatus.wantToRead);
      await addBook(2, BookStatus.reading);
      await addBook(3, BookStatus.finished);
      await addBook(4, BookStatus.paused);
      await addBook(5, BookStatus.stopped);

      final all = await bookDao.searchBooks(const ShelfFilter());
      expect(all.map((b) => b.userBookId).toSet(), {1, 2, 3, 4, 5});

      final picked = await bookDao.searchBooks(
        const ShelfFilter(statuses: {BookStatus.reading, BookStatus.paused}),
      );
      expect(picked.map((b) => b.userBookId).toSet(), {2, 4});
    });

    test('독서 상태와 기존 완독 필터(카테고리·명작)를 함께 적용한다', () async {
      await addBook(1, BookStatus.reading, category: '소설', masterpiece: true);
      await addBook(2, BookStatus.finished, category: '소설', masterpiece: true);
      await addBook(3, BookStatus.finished, category: '소설');
      await addBook(4, BookStatus.finished, category: '경제', masterpiece: true);

      final result = await bookDao.searchBooks(
        const ShelfFilter(
          statuses: {BookStatus.finished},
          categories: {'소설'},
          masterpieceOnly: true,
        ),
      );
      expect(result.map((b) => b.userBookId), [2]);
    });
  });

  group('searchMemos', () {
    test('강조 마크업을 지운 평문으로 찾고, 다른 소유자의 메모는 제외한다', () async {
      await addBook(1, BookStatus.reading);
      final mine = await addMemo(owner, 1, '삶의 ::hl[[의미]]를 생각했다');
      await addMemo(otherOwner, 1, '삶의 의미를 생각했다');

      final hits = await noteDao.searchMemos(
        ownerUserId: owner,
        keyword: '삶의 의미',
      );

      expect(hits.map((h) => h.memo.id), [mine.id]);
      expect(hits.single.note.id, mine.noteId);
      expect(hits.single.note.userBookId, 1);
    });

    test('강조 구문이 아닌 글자 그대로의 ]]도 화면에 보이는 대로 찾는다', () async {
      await addBook(1, BookStatus.reading);
      final plain = await addMemo(owner, 1, '배열 [[1]] 표기');
      final highlighted = await addMemo(owner, 1, '::hl[[배열]] [[2]] 표기');

      final hits = await noteDao.searchMemos(
        ownerUserId: owner,
        keyword: '[[1]]',
      );
      expect(hits.map((h) => h.memo.id), [plain.id]);

      // 강조가 검색어 중간에 걸쳐도 평문 기준으로 찾는다.
      final spanning = await noteDao.searchMemos(
        ownerUserId: owner,
        keyword: '배열 [[2]]',
      );
      expect(spanning.map((h) => h.memo.id), [highlighted.id]);
    });

    test('%·_는 와일드카드가 아니라 글자 그대로 찾는다', () async {
      await addBook(1, BookStatus.reading);
      final exact = await addMemo(owner, 1, '진도 50% 달성');
      await addMemo(owner, 1, '진도 50쪽 달성');

      final hits = await noteDao.searchMemos(
        ownerUserId: owner,
        keyword: '50%',
      );
      expect(hits.map((h) => h.memo.id), [exact.id]);
    });

    test('검색어가 비면 조회하지 않는다', () async {
      await addBook(1, BookStatus.reading);
      await addMemo(owner, 1, '아무 메모');
      expect(
        await noteDao.searchMemos(ownerUserId: owner, keyword: ' '),
        isEmpty,
      );
    });
  });

  group('searchByKeyword(독후감)', () {
    test('제목이나 본문에서 찾고, 숨김·다른 소유자 독후감은 제외한다', () async {
      await addBook(1, BookStatus.finished);
      final byTitle = await addReflection(
        owner,
        1,
        title: '몰입에 대하여',
        body: '본문',
      );
      final byBody = await addReflection(
        owner,
        1,
        title: '제목',
        body: '깊게 몰입하는 시간',
      );
      final hidden = await addReflection(owner, 1, title: '몰입', body: '몰입');
      await addReflection(otherOwner, 1, title: '몰입', body: '몰입');
      final db = await BookshelfDatabase.instance();
      await db.update(
        'book_reflection',
        {'is_hidden': 1},
        where: 'id = ?',
        whereArgs: [hidden.id],
      );

      final hits = await reflectionDao.searchByKeyword(
        ownerUserId: owner,
        keyword: '몰입',
      );
      expect(hits.map((r) => r.id).toSet(), {byTitle.id, byBody.id});
    });
  });
}
