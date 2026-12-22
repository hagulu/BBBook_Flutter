import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bbbook/core/network/api_client.dart';
import 'package:bbbook/features/book_detail/data/book_detail_api.dart';
import 'package:bbbook/features/book_record/data/book_record_api.dart';
import 'package:bbbook/features/book_record/data/book_record_repository.dart';
import 'package:bbbook/features/book_search/data/book_search_api.dart';
import 'package:bbbook/features/bookshelf/data/bookshelf_api.dart';
import 'package:bbbook/features/bookshelf/data/bookshelf_dao.dart';
import 'package:bbbook/features/bookshelf/data/bookshelf_database.dart';
import 'package:bbbook/features/bookshelf/data/bookshelf_repository.dart';
import 'package:bbbook/features/bookshelf/models/book_item.dart';
import 'package:bbbook/features/bookshelf/models/book_status.dart';
import 'package:bbbook/features/record_sync/data/record_sync_api.dart';
import 'package:bbbook/features/storage_mode/data/storage_mode_store.dart';
import 'package:bbbook/features/tag/data/tag_api.dart';
import 'package:bbbook/features/tag/data/tag_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 서버 저장 모드의 서지 정보 자동 보완: 빈 칸이 있을 때만 상세 API를 한 번
/// 부르고 성공하면 동기화하며, 실패는 조용히 넘기는지 검증한다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final databaseDirectory = await Directory.systemTemp.createTemp(
      'server_catalog_fill_test',
    );
    await databaseFactory.setDatabasesPath(databaseDirectory.path);
    await databaseFactory.deleteDatabase(
      path.join(databaseDirectory.path, 'bookshelf.db'),
    );
    await BookshelfDatabase.instance();
  });

  setUp(() async {
    final db = await BookshelfDatabase.instance();
    await db.transaction((txn) async {
      await txn.delete('user_book_tag_map');
      await txn.delete('tag');
      await txn.delete('user_book');
      await txn.delete('sync_meta');
    });
  });

  const isbn13 = '9788936434120';
  final syncedAt = DateTime.utc(2026, 9, 1);

  BookRecordRepository buildRepository(_DetailAdapter adapter) {
    final client = ApiClient(baseUrl: 'https://example.test');
    client.dio.httpClientAdapter = adapter;
    final bookshelfRepository = BookshelfRepository(
      api: BookshelfApi(apiClient: client),
      recordApi: BookRecordApi(apiClient: client),
      bookDetailApi: BookDetailApi(apiClient: client),
      bookSearchApi: BookSearchApi(apiClient: client),
    );
    return BookRecordRepository(
      api: BookRecordApi(apiClient: client),
      catalogApi: BookDetailApi(apiClient: client),
      bookshelfRepository: bookshelfRepository,
      tagRepository: TagRepository(
        api: TagApi(apiClient: client),
        recordSyncApi: RecordSyncApi(client),
        bookshelfRepository: bookshelfRepository,
      ),
      storageMode: _ServerStorageMode(),
    );
  }

  Future<void> seedBook({
    String? coverImageUrl,
    String? author,
    String? publisher,
    int? statsTotalPages,
  }) async {
    await const BookshelfDao().reconcile([
      BookItem(
        userBookId: 701,
        serverId: 9701,
        isbn13: isbn13,
        title: '책',
        author: author,
        publisher: publisher,
        statsTotalPages: statsTotalPages,
        coverImageUrl: coverImageUrl,
        status: BookStatus.reading,
        currentPage: 0,
        isMasterpiece: false,
        rereadCount: 0,
        tags: const [],
        createdAt: syncedAt,
        updatedAt: syncedAt,
      ),
    ], syncedAt);
  }

  test('빈 값이 있으면 상세 API를 한 번 부르고 동기화한다', () async {
    await seedBook(author: '저자', publisher: '출판사', statsTotalPages: 216);
    final adapter = _DetailAdapter(
      (_) => _jsonResponse(200, {
        'userBookId': 9701,
        'updatedAt': syncedAt.toIso8601String(),
      }),
    );
    var syncCount = 0;

    final synced = await buildRepository(
      adapter,
    ).fillMissingFromServer(701, isbn13: isbn13, sync: () async => syncCount++);

    expect(synced, isTrue);
    expect(adapter.paths, ['/api/me/books/9701']);
    expect(syncCount, 1);
  });

  test('빈 값이 없으면 상세 API를 부르지 않는다', () async {
    await seedBook(
      coverImageUrl: 'https://image.example/cover.jpg',
      author: '저자',
      publisher: '출판사',
      statsTotalPages: 216,
    );
    final adapter = _DetailAdapter((_) => _jsonResponse(200, {}));
    var syncCount = 0;

    final synced = await buildRepository(
      adapter,
    ).fillMissingFromServer(701, isbn13: isbn13, sync: () async => syncCount++);

    expect(synced, isFalse);
    expect(adapter.paths, isEmpty);
    expect(syncCount, 0);
  });

  test('상세 API가 실패하면 동기화하지 않고 오류도 내지 않는다', () async {
    await seedBook();
    final adapter = _DetailAdapter(
      (_) => _jsonResponse(404, {'success': false, 'message': '없음'}),
    );
    var syncCount = 0;

    final synced = await buildRepository(
      adapter,
    ).fillMissingFromServer(701, isbn13: isbn13, sync: () async => syncCount++);

    expect(synced, isFalse);
    expect(adapter.paths, ['/api/me/books/9701']);
    expect(syncCount, 0);
  });
}

class _ServerStorageMode extends StorageModeStore {
  @override
  Future<bool> isLocal() async => false;
}

class _DetailAdapter implements HttpClientAdapter {
  _DetailAdapter(this.onDetail);

  final ResponseBody Function(RequestOptions options) onDetail;
  final paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.path);
    return onDetail(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(int statusCode, Map<String, dynamic> data) {
  final body = data.containsKey('success')
      ? data
      : {'success': true, 'data': data};
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}
