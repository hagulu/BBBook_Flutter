import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:uuid/uuid.dart';

import '../../bookshelf/models/book_category.dart';
import '../../bookshelf/models/book_status.dart';
import '../models/external_import_models.dart';

/// "완독 기록 가져오기" CSV(`docs/porting-reference/my-import.md`,
/// `api-me-books-import-finished-csv-post.md`) 파서.
///
/// 서버 CSV Import와 같은 규칙으로 행마다 검증해, 조건을 어긴 행만
/// [ExternalImportParseResult.rowFailures]로 모으고 나머지 행은 `status`
/// 컬럼의 상태(비우면 완독)로 넘긴다. 기존 책과 같은 ISBN이면 건너뛰는 처리는 분석 이후
/// [ExternalImportController]의 충돌 제외 규칙이 맡는다.
class FinishedCsvImporter {
  const FinishedCsvImporter({this.uuid = const Uuid()});

  final Uuid uuid;

  static const headers = [
    'title',
    'author',
    'publisher',
    'isbn13',
    'total_pages',
    'status',
    'started_at',
    'finished_at',
    'my_rating',
    'short_review',
    'source_type',
    'platform_name',
    'difficulty',
    'discovery_source',
    'is_masterpiece',
    'reread_count',
    'tags',
    'category',
  ];

  static const _maxTextLength = 255;
  static const _maxShortReviewLength = 150;
  static const _maxPlatformNameLength = 50;
  static const _maxDiscoverySourceLength = 50;
  static const _maxTagLength = 15;
  static const _maxTagsPerBook = 10;

  /// 한 파일에서 가져올 수 있는 데이터 행(헤더 제외) 수. 넘으면 서버처럼
  /// 어떤 행도 가져오지 않는다.
  static const maxDataRows = 2000;

  static final _isbnSeparatorPattern = RegExp(r'[-\s]');
  static final _isbnPattern = RegExp(r'^\d{13}$');
  static final _pagesPattern = RegExp(r'^\d+$');
  static final _ratingPattern = RegExp(r'^\d+(\.\d)?$');
  static final _statusPattern = RegExp(r'^[A-Za-z_]+$');
  static final _datePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// 분석 때 고른 장르가 [active](저장 직전 활성 카테고리 목록)에 같은
  /// id·code로 모두 남아 있는지 확인한다. 분석 뒤 목록이 바뀌었는데 그대로
  /// 저장하면 서버 Import는 BOOK_CATEGORY_NOT_FOUND로 전체가 실패하고, 로컬
  /// 저장은 장르를 조용히 잃는다.
  static bool categoriesStillActive(
    List<ExternalBookImportItem> books,
    List<BookCategory> active,
  ) {
    final activeKeys = {
      for (final category in active) '${category.id}|${category.code}',
    };
    return books.every(
      (book) => switch (book.category) {
        null => true,
        final category => activeKeys.contains(
          '${category.id}|${category.code}',
        ),
      },
    );
  }

  /// [categories]는 장르(`category`) 판정 기준인 활성 카테고리 목록이다.
  /// 불러오지 못했으면 null을 넘긴다. 그때 category 값이 있는 행이 하나라도
  /// 있으면 행 실패 대신 파일 단위 오류로 알리고, 없으면 그대로 진행한다.
  ExternalImportParseResult parseBytes(
    Uint8List bytes, {
    List<BookCategory>? categories,
  }) {
    final categoryLookup = categories == null
        ? null
        : _CategoryLookup(categories);
    final String contents;
    try {
      contents = utf8.decode(bytes);
    } on FormatException {
      throw const ExternalImportException(
        'UTF-8로 저장된 CSV 파일만 가져올 수 있어요.',
        reason: 'csv_not_utf8',
      );
    }

    // CSV 디코더는 닫히지 않은 따옴표도 파일 끝에서 값으로 확정하므로,
    // 서버(INVALID_CSV_FILE)처럼 파일 전체를 거절하려면 먼저 확인한다.
    if (_hasUnclosedQuote(contents)) {
      throw const ExternalImportException(
        'CSV 파일을 읽지 못했어요. 닫히지 않은 따옴표가 있는지 확인해 주세요.',
        reason: 'csv_unclosed_quote',
      );
    }

    final List<List<dynamic>> rows;
    try {
      rows = csv.decode(contents);
    } catch (_) {
      throw const ExternalImportException(
        'CSV 파일을 읽지 못했어요. 파일 내용을 확인해 주세요.',
        reason: 'csv_decode_failed',
      );
    }
    if (rows.isEmpty) {
      throw const ExternalImportException(
        '비어 있는 CSV 파일이에요.',
        reason: 'csv_empty',
      );
    }

    final columns = <String, int>{};
    for (var index = 0; index < rows.first.length; index++) {
      final header = rows.first[index]
          .toString()
          .replaceFirst('\ufeff', '')
          .trim();
      if (header.isNotEmpty) columns.putIfAbsent(header, () => index);
    }
    // title 외 컬럼은 모두 선택이다. 헤더에 없는 컬럼은 빈 값으로 본다
    // (기존 10개 컬럼 CSV도 그대로 가져온다).
    if (!columns.containsKey('title')) {
      throw const ExternalImportException(
        'CSV 형식이 올바르지 않아요. 첫 줄의 헤더를 확인해 주세요.',
        reason: 'csv_headers_not_supported',
      );
    }

    // 행 식별자의 기준. 같은 파일(내용이 같은 파일)을 다시 고르면 같은 행이
    // 같은 식별자를 받는다 — 완료 응답을 잃은 뒤 같은 파일로 재시도해도 ISBN
    // 없는 책이 다시 만들어지지 않는다. 내용이 하나라도 다르면 다른 파일로 본다.
    final fileKey = uuid.v5(Namespace.url.value, 'finished_csv|$contents');
    final headerColumnCount = rows.first.length;
    final books = <ExternalBookImportItem>[];
    final failures = <ExternalImportRowFailure>[];
    var dataRowCount = 0;
    var hasCategoryValue = false;
    for (var rowIndex = 1; rowIndex < rows.length; rowIndex++) {
      final row = rows[rowIndex];
      String value(String header) {
        final index = columns[header];
        if (index == null || index >= row.length) return '';
        return row[index]?.toString().trim() ?? '';
      }

      // 파일 끝 빈 줄처럼 모든 칸이 빈 행은 데이터 행으로 세지 않는다.
      if (headers.every((header) => value(header).isEmpty)) continue;
      dataRowCount++;
      if (dataRowCount > maxDataRows) {
        throw const ExternalImportException(
          '한 파일에서는 기록을 최대 $maxDataRows행까지 가져올 수 있어요.',
          reason: 'csv_too_many_rows',
        );
      }
      // 서버처럼 빈 행은 번호에서 빼고 헤더(1) 다음부터 센다. 행 식별자는
      // 재시도 때 바뀌지 않도록 디코딩 위치(rowIndex) 기준을 그대로 쓴다.
      final displayRow = dataRowCount + 1;

      final title = value('title');
      // 서버처럼 헤더보다 칸이 적은 행은 그 행만 실패로 남기고 계속한다.
      if (row.length < headerColumnCount) {
        failures.add(
          ExternalImportRowFailure(
            row: displayRow,
            title: title.isEmpty ? null : title,
            reason: '헤더보다 칸 수가 적어요. 쉼표 개수를 확인해 주세요.',
          ),
        );
        continue;
      }
      final parsed = _parseRow(
        value,
        sourceBookId: uuid.v5(Namespace.url.value, '$fileKey|${rowIndex + 1}'),
        categories: categoryLookup,
      );
      switch (parsed) {
        case _RowFailure(:final reason):
          failures.add(
            ExternalImportRowFailure(
              row: displayRow,
              title: title.isEmpty ? null : title,
              reason: reason,
            ),
          );
        case _RowBook(:final book):
          books.add(book);
        case _RowNeedsCategories():
          hasCategoryValue = true;
      }
    }
    if (dataRowCount == 0) {
      throw const ExternalImportException(
        'CSV 파일에 가져올 기록이 없어요.',
        reason: 'csv_no_rows',
      );
    }
    // 목록 없이 판정하면 서버와 결과가 달라지므로, 앞 컬럼 검증을 통과해
    // 장르 판정이 필요한 행이 있으면 목록을 불러올 수 있을 때 다시 시도하게
    // 한다. 앞 컬럼에서 이미 실패한 행의 장르 값은 영향을 주지 않는다.
    if (categoryLookup == null && hasCategoryValue) {
      throw const ExternalImportException(
        '장르 정보를 불러오지 못했어요. 네트워크 연결 후 다시 시도해 주세요.',
        reason: 'csv_categories_unavailable',
      );
    }

    return ExternalImportParseResult(
      source: ExternalImportSource.finishedCsv,
      books: books,
      discoveredBookCount: dataRowCount,
      skippedItemCount: failures.length,
      warningCount: 0,
      rowFailures: failures,
    );
  }

  _RowResult _parseRow(
    String Function(String header) value, {
    required String sourceBookId,
    required _CategoryLookup? categories,
  }) {
    final title = value('title');
    if (title.isEmpty) return const _RowFailure('제목이 비어 있어요.');
    if (title.length > _maxTextLength) {
      return const _RowFailure('제목은 255자까지 입력할 수 있어요.');
    }
    final author = value('author');
    if (author.length > _maxTextLength) {
      return const _RowFailure('저자는 255자까지 입력할 수 있어요.');
    }
    final publisher = value('publisher');
    if (publisher.length > _maxTextLength) {
      return const _RowFailure('출판사는 255자까지 입력할 수 있어요.');
    }

    final isbn13 = value('isbn13').replaceAll(_isbnSeparatorPattern, '');
    if (isbn13.isNotEmpty && !_isbnPattern.hasMatch(isbn13)) {
      return const _RowFailure('ISBN-13은 13자리 숫자로 입력해 주세요.');
    }

    final rawPages = value('total_pages');
    int? totalPages;
    if (rawPages.isNotEmpty) {
      totalPages = _pagesPattern.hasMatch(rawPages)
          ? int.tryParse(rawPages)
          : null;
      if (totalPages == null || totalPages <= 0) {
        return const _RowFailure('총 페이지 수는 1 이상의 숫자로 입력해 주세요.');
      }
    }

    // 비어 있으면 완독(status 컬럼이 없던 기존 완독 CSV와 호환).
    final rawStatus = value('status');
    final BookStatus status;
    if (rawStatus.isEmpty) {
      status = BookStatus.finished;
    } else {
      final parsed = _parseStatus(rawStatus);
      if (parsed == null) {
        return const _RowFailure(
          'status는 WANT_TO_READ, READING, FINISHED, PAUSED, STOPPED 중 하나여야 합니다',
        );
      }
      status = parsed;
    }
    final isFinished = status == BookStatus.finished;

    // 날짜 형식은 상태와 무관하게 항상 검증하고, 저장 여부만 상태로 정한다.
    final rawStartedAt = value('started_at');
    DateTime? startedAt;
    if (rawStartedAt.isNotEmpty) {
      startedAt = _parseDate(rawStartedAt);
      if (startedAt == null) {
        return const _RowFailure('시작일은 yyyy-MM-dd 형식으로 입력해 주세요.');
      }
    }

    final rawFinishedAt = value('finished_at');
    DateTime? finishedAt;
    if (rawFinishedAt.isNotEmpty) {
      finishedAt = _parseDate(rawFinishedAt);
      if (finishedAt == null) {
        return const _RowFailure('완독일은 yyyy-MM-dd 형식으로 입력해 주세요.');
      }
    }
    if (isFinished) {
      finishedAt ??= _todayInKst();
      // 완독일을 비워 오늘로 채운 경우도 같은 기준으로 비교한다.
      if (startedAt != null && startedAt.isAfter(finishedAt)) {
        return const _RowFailure('시작일이 완독일보다 늦어요.');
      }
    } else {
      // 완독일은 완독 책만, 시작일은 읽고 싶어요가 아닐 때만 저장한다.
      finishedAt = null;
      if (status == BookStatus.wantToRead) startedAt = null;
    }

    final rawRating = value('my_rating');
    double? rating;
    if (rawRating.isNotEmpty) {
      rating = _ratingPattern.hasMatch(rawRating)
          ? double.tryParse(rawRating)
          : null;
      if (rating == null || rating < 0.5 || rating > 5.0) {
        return const _RowFailure('별점은 0.5 ~ 5.0 사이로, 소수점 첫째 자리까지 입력해 주세요.');
      }
    }

    final shortReview = value('short_review');
    if (shortReview.length > _maxShortReviewLength) {
      return const _RowFailure('한줄 감상은 150자까지 입력할 수 있어요.');
    }

    final rawSourceType = value('source_type');
    ExternalBookSourceType? sourceType;
    if (rawSourceType.isNotEmpty) {
      sourceType = _parseSourceType(rawSourceType);
      if (sourceType == null) {
        return const _RowFailure(
          '독서 매체는 PAPER_BOOK, EBOOK, AUDIO_BOOK 중 하나로 입력해 주세요.',
        );
      }
    }

    final platformName = value('platform_name');
    if (platformName.length > _maxPlatformNameLength) {
      return const _RowFailure('플랫폼명은 50자까지 입력할 수 있어요.');
    }

    final rawDifficulty = value('difficulty');
    final difficulty = _parseDifficulty(rawDifficulty);
    // 앱·웹은 세 저장값만 난이도로 표시하므로, 그 밖의 값은 저장해도 보이지
    // 않는다. 독서 매체처럼 허용 값이 아니면 그 행을 실패로 알린다.
    if (rawDifficulty.isNotEmpty && difficulty == null) {
      return const _RowFailure('난이도는 EASY, MODERATE, HARD 중 하나로 입력해 주세요.');
    }

    final discoverySource = value('discovery_source');
    if (discoverySource.length > _maxDiscoverySourceLength) {
      return const _RowFailure('알게 된 경로는 50자까지 입력할 수 있어요.');
    }

    final rawMasterpiece = value('is_masterpiece').toLowerCase();
    final bool isMasterpiece;
    switch (rawMasterpiece) {
      case '' || 'false':
        isMasterpiece = false;
      case 'true':
        isMasterpiece = true;
      default:
        return const _RowFailure('명작 여부는 true 또는 false로 입력해 주세요.');
    }

    final rawRereadCount = value('reread_count');
    var rereadCount = isFinished ? 1 : 0;
    if (rawRereadCount.isNotEmpty) {
      final parsed = _pagesPattern.hasMatch(rawRereadCount)
          ? int.tryParse(rawRereadCount)
          : null;
      if (parsed == null || parsed <= 0) {
        return const _RowFailure('회독 수는 1 이상의 숫자로 입력해 주세요.');
      }
      rereadCount = parsed;
    }

    final tags = <String>{
      for (final tag in value('tags').split('|'))
        if (tag.trim().isNotEmpty) tag.trim(),
    }.toList(growable: false);
    if (tags.any((tag) => tag.length > _maxTagLength)) {
      return const _RowFailure('태그는 하나에 15자까지 입력할 수 있어요.');
    }
    if (tags.length > _maxTagsPerBook) {
      return const _RowFailure('태그는 책 한 권에 10개까지 입력할 수 있어요.');
    }

    // 목록이 없으면(null) 값이 있는 행은 판정을 미루고 [parseBytes]가 파일
    // 오류로 막는다.
    final rawCategory = value('category');
    BookCategory? category;
    if (rawCategory.isNotEmpty) {
      if (categories == null) return const _RowNeedsCategories();
      category = categories.find(rawCategory);
      if (category == null) {
        return const _RowFailure('장르는 정해진 카테고리 코드(예: LITERATURE)로 입력해 주세요.');
      }
    }

    final isAudioBook = sourceType == ExternalBookSourceType.audioBook;
    return _RowBook(
      ExternalBookImportItem(
        source: ExternalImportSource.finishedCsv,
        // ISBN 없는 행은 서버처럼 내용(제목 등)으로 중복을 검사하지 않는다.
        // 식별자는 파일 내용과 행 번호로 정해([parseBytes]) 같은 제목의 다른
        // 행이나 다른 파일의 행과 합쳐지지 않고, 같은 파일의 같은 행만 같다.
        sourceBookId: sourceBookId,
        title: title,
        author: author.isEmpty ? null : author,
        publisher: publisher.isEmpty ? null : publisher,
        isbn13: isbn13.isEmpty ? null : isbn13,
        status: status,
        // 완독 책은 진행 위치를 끝으로 맞추고(오디오북은 퍼센트 기준), 그 외
        // 상태는 처음(0)에서 시작한다.
        currentPage: !isFinished
            ? 0
            : isAudioBook
            ? 100
            : totalPages ?? 0,
        totalPages: totalPages,
        rating: rating,
        shortReview: shortReview.isEmpty ? null : shortReview,
        startedAt: startedAt,
        finishedAt: finishedAt,
        rereadCount: rereadCount,
        sourceType: sourceType,
        // 종이책은 플랫폼을 쓰지 않으므로 값이 있어도 무시한다.
        platformName:
            platformName.isEmpty ||
                sourceType == ExternalBookSourceType.paperBook
            ? null
            : platformName,
        difficulty: difficulty,
        discoverySource: discoverySource.isEmpty ? null : discoverySource,
        isMasterpiece: isMasterpiece,
        notes: const [],
        tags: tags,
        category: category == null
            ? null
            : ExternalImportCategory(
                id: category.id,
                code: category.code,
                name: category.name,
              ),
      ),
    );
  }

  /// RFC 4180 기준으로 값 맨 앞에서 연 따옴표가 파일 끝까지 닫히지 않았는지
  /// 본다. 값 중간의 따옴표는 글자로 보고, 따옴표 안의 `""`는 이스케이프다.
  static bool _hasUnclosedQuote(String contents) {
    final text = contents.replaceFirst('﻿', '');
    var inQuotes = false;
    var atFieldStart = true;
    for (var index = 0; index < text.length; index++) {
      final char = text[index];
      if (inQuotes) {
        if (char != '"') continue;
        if (index + 1 < text.length && text[index + 1] == '"') {
          index++;
        } else {
          inQuotes = false;
        }
      } else if (char == '"' && atFieldStart) {
        inQuotes = true;
        atFieldStart = false;
      } else {
        atFieldStart = char == ',' || char == '\n' || char == '\r';
      }
    }
    return inQuotes;
  }

  /// 서버처럼 상태 코드만 받는다(대소문자 무시). 한글 표기 등은 실패다.
  BookStatus? _parseStatus(String value) {
    // 대문자 변환 전에 ASCII 영문·밑줄만인지 본다. 'FıNISHED'(터키어 ı)처럼
    // 변환 뒤에야 코드와 같아지는 값은 서버처럼 실패로 둔다.
    if (!_statusPattern.hasMatch(value)) return null;
    return switch (value.toUpperCase()) {
      'WANT_TO_READ' => BookStatus.wantToRead,
      'READING' => BookStatus.reading,
      'FINISHED' => BookStatus.finished,
      'PAUSED' => BookStatus.paused,
      'STOPPED' => BookStatus.stopped,
      _ => null,
    };
  }

  /// 웹 AI 프롬프트가 안내하던 `AUDIOBOOK` 표기로 만든 파일도 오디오북으로
  /// 받아준다. 저장 값은 API 규격(`AUDIO_BOOK`)을 따른다.
  ExternalBookSourceType? _parseSourceType(String value) {
    return switch (value.toUpperCase()) {
      'PAPER_BOOK' => ExternalBookSourceType.paperBook,
      'EBOOK' => ExternalBookSourceType.ebook,
      'AUDIO_BOOK' || 'AUDIOBOOK' => ExternalBookSourceType.audioBook,
      _ => null,
    };
  }

  /// 앱과 웹은 난이도를 `EASY`/`MODERATE`/`HARD`로 저장하고 표시할 때만
  /// 한글로 바꾼다(`DifficultyLevel`). 대소문자나 한글 표기로 적은 값도 이
  /// 저장값으로 맞춘다.
  String? _parseDifficulty(String value) {
    return switch (value.toUpperCase()) {
      'EASY' || '쉬움' => 'EASY',
      'MODERATE' || '보통' => 'MODERATE',
      'HARD' || '어려움' => 'HARD',
      _ => null,
    };
  }

  DateTime? _parseDate(String value) {
    final match = _datePattern.firstMatch(value);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final parsed = DateTime(year, month, day);
    return parsed.year == year && parsed.month == month && parsed.day == day
        ? parsed
        : null;
  }

  /// 서버가 `X-Timezone: Asia/Seoul` 기준 오늘로 채우는 것과 같게, 기기
  /// 타임존과 무관하게 KST(UTC+9) 기준 오늘 날짜를 쓴다.
  DateTime _todayInKst() {
    final kstNow = DateTime.now().toUtc().add(const Duration(hours: 9));
    return DateTime(kstNow.year, kstNow.month, kstNow.day);
  }
}

/// 서버 CSV Import와 같이 활성 카테고리의 code로만 장르를 찾는다(대소문자
/// 무시). 한글 이름 등 그 밖의 값은 찾지 않는다.
class _CategoryLookup {
  _CategoryLookup(List<BookCategory> categories)
    : _byCode = {
        for (final category in categories)
          category.code.toUpperCase(): category,
      };

  final Map<String, BookCategory> _byCode;

  BookCategory? find(String value) => _byCode[value.toUpperCase()];
}

sealed class _RowResult {
  const _RowResult();
}

class _RowFailure extends _RowResult {
  const _RowFailure(this.reason);

  final String reason;
}

/// 앞 컬럼 검증은 통과했지만 카테고리 목록이 없어 장르를 판정하지 못한 행.
class _RowNeedsCategories extends _RowResult {
  const _RowNeedsCategories();
}

class _RowBook extends _RowResult {
  const _RowBook(this.book);

  final ExternalBookImportItem book;
}
