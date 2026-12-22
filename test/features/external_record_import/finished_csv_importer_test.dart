import 'dart:convert';
import 'dart:typed_data';

import 'package:bbbook/features/bookshelf/models/book_category.dart';
import 'package:bbbook/features/bookshelf/models/book_status.dart';
import 'package:bbbook/features/external_record_import/data/finished_csv_importer.dart';
import 'package:bbbook/features/external_record_import/models/external_import_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _categories = [
  BookCategory(id: 1, code: 'HUMANITIES', name: '인문', colorHex: '#111111'),
  BookCategory(id: 2, code: 'LITERATURE', name: '문학', colorHex: '#222222'),
  BookCategory(
    id: 3,
    code: 'SOCIETY_POLITICS',
    name: '사회/정치',
    colorHex: '#333333',
  ),
];

const _invalidCategoryReason = '장르는 정해진 카테고리 코드(예: LITERATURE)로 입력해 주세요.';

Uint8List _bytes(String contents) => Uint8List.fromList(utf8.encode(contents));

/// 현재 헤더(category 포함)로 title·category만 채운 CSV.
String _csv(List<(String title, String category)> rows) {
  final header = FinishedCsvImporter.headers.join(',');
  final blanks = List.filled(FinishedCsvImporter.headers.length - 2, '');
  return [
    header,
    for (final (title, category) in rows)
      [title, ...blanks, category].join(','),
  ].join('\n');
}

/// 현재 헤더로 행마다 지정한 컬럼만 채운 CSV.
String _rowCsv(List<Map<String, String>> rows) {
  const headers = FinishedCsvImporter.headers;
  return [
    headers.join(','),
    for (final row in rows)
      [for (final header in headers) row[header] ?? ''].join(','),
  ].join('\n');
}

void main() {
  const importer = FinishedCsvImporter();

  test('category는 코드로만 찾고 대소문자·앞뒤 공백은 무시한다', () {
    final result = importer.parseBytes(
      _bytes(
        _csv([
          ('책1', 'literature'),
          ('책2', 'Society_Politics'),
          ('책3', ' HUMANITIES '),
        ]),
      ),
      categories: _categories,
    );

    expect(result.rowFailures, isEmpty);
    expect(result.books.map((book) => book.category?.code), [
      'LITERATURE',
      'SOCIETY_POLITICS',
      'HUMANITIES',
    ]);
    final first = result.books.first.category!;
    expect(first.id, 2);
    expect(first.name, '문학');
  });

  test('한글 이름은 장르로 받지 않고 그 행만 실패한다', () {
    final result = importer.parseBytes(
      _bytes(_csv([('책1', '문학'), ('책2', 'LITERATURE')])),
      categories: _categories,
    );

    expect(result.rowFailures.single.row, 2);
    expect(result.rowFailures.single.reason, _invalidCategoryReason);
    expect(result.books.single.title, '책2');
  });

  test('목록에 없는 category는 그 행만 실패하고 빈 값은 null이다', () {
    final result = importer.parseBytes(
      _bytes(_csv([('책1', '소설'), ('책2', ''), ('책3', 'Literature')])),
      categories: _categories,
    );

    expect(result.rowFailures, hasLength(1));
    expect(result.rowFailures.single.row, 2);
    expect(result.rowFailures.single.reason, _invalidCategoryReason);
    expect(result.books.map((book) => book.title), ['책2', '책3']);
    expect(result.books.first.category, isNull);
    expect(result.books.last.category?.code, 'LITERATURE');
  });

  test('앞 컬럼 오류가 있으면 그 오류가 사유가 된다', () {
    final header = FinishedCsvImporter.headers.join(',');
    final values = List.filled(FinishedCsvImporter.headers.length, '');
    values[0] = '책1';
    values[FinishedCsvImporter.headers.indexOf('tags')] = List.generate(
      11,
      (index) => '태그$index',
    ).join('|');
    values[FinishedCsvImporter.headers.indexOf('category')] = '없는장르';

    final result = importer.parseBytes(
      _bytes('$header\n${values.join(',')}'),
      categories: _categories,
    );

    expect(result.rowFailures.single.reason, '태그는 책 한 권에 10개까지 입력할 수 있어요.');
  });

  test('category 컬럼이 없는 기존 CSV도 그대로 가져온다', () {
    final header = FinishedCsvImporter.headers
        .where((name) => name != 'category')
        .join(',');
    final row = ['책1', ...List.filled(header.split(',').length - 1, '')];

    final result = importer.parseBytes(
      _bytes('$header\n${row.join(',')}'),
      categories: _categories,
    );

    expect(result.rowFailures, isEmpty);
    expect(result.books.single.category, isNull);
  });

  test('category만 채운 행도 빈 행이 아니므로 데이터 행으로 센다', () {
    final result = importer.parseBytes(
      _bytes(_csv([('책1', ''), ('', 'LITERATURE')])),
      categories: _categories,
    );

    expect(result.discoveredBookCount, 2);
    expect(result.rowFailures.single.reason, '제목이 비어 있어요.');
  });

  group('저장 직전 장르 확인', () {
    final books = importer
        .parseBytes(
          _bytes(_csv([('책1', 'LITERATURE'), ('책2', '')])),
          categories: _categories,
        )
        .books;

    test('고른 장르가 모두 활성이면 통과한다', () {
      expect(
        FinishedCsvImporter.categoriesStillActive(books, _categories),
        isTrue,
      );
    });

    test('고른 장르가 목록에서 빠졌거나 id가 바뀌었으면 막는다', () {
      expect(
        FinishedCsvImporter.categoriesStillActive(books, [_categories.first]),
        isFalse,
      );
      expect(
        FinishedCsvImporter.categoriesStillActive(books, const [
          BookCategory(id: 99, code: 'LITERATURE', name: '문학', colorHex: '#0'),
        ]),
        isFalse,
      );
    });
  });

  group('파일 형식', () {
    test('닫히지 않은 따옴표가 있으면 파일 전체를 거절한다', () {
      expect(
        () => importer.parseBytes(
          _bytes('title,status,short_review\n책,READING,"메모'),
        ),
        throwsA(
          isA<ExternalImportException>().having(
            (error) => error.reason,
            'reason',
            'csv_unclosed_quote',
          ),
        ),
      );
    });

    test('따옴표로 감싼 쉼표·이스케이프·값 중간 따옴표는 정상으로 본다', () {
      final result = importer.parseBytes(
        _bytes(
          'title,short_review\n"책, 하나","그가 ""좋다""고 했다"\n'
          '12" 레코드,',
        ),
      );

      expect(result.rowFailures, isEmpty);
      expect(result.books.map((book) => book.title), ['책, 하나', '12" 레코드']);
      expect(result.books.first.shortReview, '그가 "좋다"고 했다');
    });

    test('실패 행 번호는 빈 행을 빼고 센다', () {
      final result = importer.parseBytes(_bytes('title,status\n , \n책,완독'));

      expect(result.rowFailures.single.row, 2);
    });
  });

  group('독서 상태(status)', () {
    const invalidStatusReason =
        'status는 WANT_TO_READ, READING, FINISHED, PAUSED, STOPPED 중 하나여야 합니다';

    test('비어 있으면 FINISHED로 보고 완독일은 오늘·회독 1·진행은 끝이다', () {
      final result = importer.parseBytes(
        _bytes(
          _rowCsv([
            {'title': '책1', 'total_pages': '300'},
          ]),
        ),
      );

      final book = result.books.single;
      expect(book.status, BookStatus.finished);
      expect(book.finishedAt, isNotNull);
      expect(book.rereadCount, 1);
      expect(book.currentPage, 300);
    });

    test('reading이면 시작일만 남고 회독 0·진행 0이다', () {
      final result = importer.parseBytes(
        _bytes(
          _rowCsv([
            {
              'title': '책1',
              'total_pages': '300',
              'status': 'reading',
              'started_at': '2025-01-01',
              'finished_at': '2025-02-01',
            },
          ]),
        ),
      );

      final book = result.books.single;
      expect(book.status, BookStatus.reading);
      expect(book.startedAt, DateTime(2025, 1, 1));
      expect(book.finishedAt, isNull);
      expect(book.rereadCount, 0);
      expect(book.currentPage, 0);
    });

    test('WANT_TO_READ이면 두 날짜를 모두 버린다', () {
      final result = importer.parseBytes(
        _bytes(
          _rowCsv([
            {
              'title': '책1',
              'status': 'WANT_TO_READ',
              'started_at': '2025-01-01',
              'finished_at': '2025-02-01',
            },
          ]),
        ),
      );

      final book = result.books.single;
      expect(book.status, BookStatus.wantToRead);
      expect(book.startedAt, isNull);
      expect(book.finishedAt, isNull);
    });

    test('FINISHED에서 시작일이 완독일보다 늦으면 실패한다', () {
      final result = importer.parseBytes(
        _bytes(
          _rowCsv([
            {
              'title': '책1',
              'status': 'FINISHED',
              'started_at': '2025-03-01',
              'finished_at': '2025-02-01',
            },
          ]),
        ),
      );

      expect(result.books, isEmpty);
      expect(result.rowFailures.single.reason, '시작일이 완독일보다 늦어요.');
    });

    test('READING은 날짜가 역순이어도 성공하고 완독일은 버린다', () {
      final result = importer.parseBytes(
        _bytes(
          _rowCsv([
            {
              'title': '책1',
              'status': 'READING',
              'started_at': '2025-03-01',
              'finished_at': '2025-02-01',
            },
          ]),
        ),
      );

      expect(result.rowFailures, isEmpty);
      expect(result.books.single.startedAt, DateTime(2025, 3, 1));
      expect(result.books.single.finishedAt, isNull);
    });

    test('"완독" 같은 한글 값은 그 행만 실패한다', () {
      final result = importer.parseBytes(
        _bytes(
          _rowCsv([
            {'title': '책1', 'status': '완독'},
            {'title': '책2', 'status': 'paused'},
          ]),
        ),
      );

      expect(result.rowFailures.single.row, 2);
      expect(result.rowFailures.single.reason, invalidStatusReason);
      expect(result.books.single.status, BookStatus.paused);
    });

    test('대문자 변환으로만 코드가 되는 값(FıNISHED)은 실패한다', () {
      final result = importer.parseBytes(
        _bytes(
          _rowCsv([
            {'title': '책1', 'status': 'FıNISHED'},
          ]),
        ),
      );

      expect(result.books, isEmpty);
      expect(result.rowFailures.single.reason, invalidStatusReason);
    });

    test('상태와 무관하게 날짜 형식은 검증하고 total_pages 오류가 먼저다', () {
      final result = importer.parseBytes(
        _bytes(
          _rowCsv([
            {
              'title': '책1',
              'status': 'WANT_TO_READ',
              'started_at': '2025/01/01',
            },
            {'title': '책2', 'total_pages': '0', 'status': '완독'},
          ]),
        ),
      );

      expect(result.rowFailures.map((failure) => failure.reason), [
        '시작일은 yyyy-MM-dd 형식으로 입력해 주세요.',
        '총 페이지 수는 1 이상의 숫자로 입력해 주세요.',
      ]);
    });

    test('컬럼 순서가 달라도 이름으로 찾는다', () {
      final result = importer.parseBytes(
        _bytes('status,title,reread_count\nSTOPPED,책1,\nREADING,책2,3'),
      );

      expect(result.books.map((book) => book.status), [
        BookStatus.stopped,
        BookStatus.reading,
      ]);
      expect(result.books.map((book) => book.rereadCount), [0, 3]);
    });
  });

  group('카테고리 목록을 불러오지 못했을 때', () {
    test('category 값이 있으면 파일 단위 오류로 알린다', () {
      expect(
        () => importer.parseBytes(
          _bytes(_csv([('책1', ''), ('책2', 'LITERATURE')])),
        ),
        throwsA(
          isA<ExternalImportException>().having(
            (error) => error.reason,
            'reason',
            'csv_categories_unavailable',
          ),
        ),
      );
    });

    test('앞 컬럼에서 실패한 행의 category는 파일 오류로 만들지 않는다', () {
      final result = importer.parseBytes(
        _bytes('title,status,category\n책1,완독,LITERATURE\n책2,READING,'),
      );

      expect(result.rowFailures.single.row, 2);
      expect(result.books.single.title, '책2');
    });

    test('category 값이 하나도 없으면 목록 없이 진행한다', () {
      final result = importer.parseBytes(
        _bytes(_csv([('책1', ''), ('책2', '')])),
      );

      expect(result.rowFailures, isEmpty);
      expect(result.books, hasLength(2));
      expect(result.books.every((book) => book.category == null), isTrue);
    });
  });
}
