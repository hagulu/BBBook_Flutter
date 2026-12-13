import 'dart:io';

import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/policy/attachment_limit_policy.dart';
import '../../record_sync/models/record_sync_payload.dart';
import '../models/book_note.dart';
import '../models/book_note_sync_changes_result.dart';

/// 노트/메모 저장·수정·삭제 및 동기화 API 호출.
///
/// 문서: ../../../../../api-doc/api-me-books-userBookId-notes-title-put.md,
/// api-me-books-userBookId-notes-memos-post.md,
/// api-me-books-userBookId-notes-memos-photo-post.md,
/// api-me-books-userBookId-notes-memos-noteMemoId-patch.md,
/// api-me-books-userBookId-notes-memos-noteMemoId-delete.md,
/// api-me-books-userBookId-notes-noteId-delete.md,
/// api-notes-noteId-images-post.md, api-me-notes-sync-changes-get.md,
/// api-me-books-userBookId-notes-memos-ai-post.md
///
/// PHOTO 메모 생성은 [postPhotoNoteMemo](사진 파일 + noteId=null/기존
/// noteId를 한 요청으로 처리) 전용이고, [postNoteMemo]는
/// SUMMARY/QUOTE/THOUGHT만 지원한다 — PHOTO를 이 API로 만들 수 없다.
/// [uploadImage]는 이미 존재하는 PHOTO 메모의 사진을 교체할 때만 쓴다
/// ([patchNoteMemo]과 짝).
///
/// 인증 필요 요청이므로 401 시 1회 재시도 후 실패하면 로그아웃 처리하는
/// [ApiClient]를 통해서만 호출한다(CLAUDE.md 인증 API 호출 규칙).
class BookNoteApi {
  BookNoteApi({
    required this._apiClient,
    AttachmentLimitPolicy? attachmentLimitPolicy,
  }) : _attachmentLimitPolicy =
           attachmentLimitPolicy ?? AttachmentLimitPolicy.defaultPolicy;

  final ApiClient _apiClient;
  final AttachmentLimitPolicy _attachmentLimitPolicy;

  /// PUT /api/me/books/{userBookId}/notes/title
  ///
  /// noteId가 null이고 title이 있으면 새 노트를 생성한다. noteId도 title도
  /// 없으면 서버는 아무것도 생성하지 않고 `data.noteId`가 null로 내려온다
  /// (호출부가 이 경우를 걸러야 한다).
  Future<({int? noteId, String? title})> putTitle({
    required int userBookId,
    required int? noteId,
    required String? title,
  }) async {
    try {
      final response = await _apiClient.dio.put<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/title',
        data: {'noteId': noteId, 'title': title},
      );
      final data = _unwrapMap(response);
      return (noteId: data['noteId'] as int?, title: data['title'] as String?);
    } on DioException catch (e) {
      throw _mapError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  /// POST /api/me/books/{userBookId}/notes/memos
  ///
  /// SUMMARY/QUOTE/THOUGHT 전용이다(PHOTO는 이 API로 만들 수 없다 —
  /// [postPhotoNoteMemo] 참고). noteId가 null이면 새 노트를 함께 생성한다.
  Future<ServerBookNoteMemo> postNoteMemo({
    required int userBookId,
    required int? noteId,
    required BookNoteMemoType memoType,
    required int? startPage,
    required int? endPage,
    required String? content,
    required bool isImportant,
    required String? clientRequestId,
    required int sortOrder,
  }) async {
    try {
      final response = await _apiClient.dio.post<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/memos',
        data: {
          'noteId': noteId,
          'memoType': memoType.dbValue,
          'startPage': startPage,
          'endPage': endPage,
          'content': content,
          'isImportant': isImportant,
          'clientRequestId': clientRequestId,
          // 로컬에서 정한 표시 순서(중간 삽입 포함)를 서버에 그대로 맞춘다.
          'sortOrder': sortOrder,
        },
      );
      final data = _unwrapMap(response);
      return ServerBookNoteMemo.fromJson(data);
    } on DioException catch (e) {
      throw _mapError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  /// POST /api/me/books/{userBookId}/notes/memos/photo
  ///
  /// PHOTO 메모를 사진 파일과 함께 한 번에 생성한다(별도 이미지 선업로드
  /// 불필요). noteId가 null이면 새 노트를 함께 만든다 — 제목 없는 새
  /// 노트에서도 이 한 번의 호출로 노트+사진 메모가 완성되므로, 중간에
  /// 실패해도 서버에 반쪽짜리(다른 타입) 메모가 남지 않는다.
  Future<ServerBookNoteMemo> postPhotoNoteMemo({
    required int userBookId,
    required int? noteId,
    required int? startPage,
    required int? endPage,
    required String? content,
    required bool isImportant,
    required File file,
    required String? clientRequestId,
    required int sortOrder,
  }) async {
    try {
      final fileName = file.path.split(Platform.pathSeparator).last;
      final formData = FormData.fromMap({
        if (noteId != null) 'noteId': noteId.toString(),
        if (startPage != null) 'startPage': startPage.toString(),
        if (endPage != null) 'endPage': endPage.toString(),
        'content': ?content,
        'isImportant': isImportant.toString(),
        'clientRequestId': ?clientRequestId,
        'sortOrder': sortOrder.toString(),
        'file': await MultipartFile.fromFile(file.path, filename: fileName),
      });
      final response = await _apiClient.dio.post<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/memos/photo',
        data: formData,
      );
      final data = _unwrapMap(response);
      return ServerBookNoteMemo.fromJson(data);
    } on DioException catch (e) {
      throw _mapError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  /// PATCH /api/me/books/{userBookId}/notes/memos/{noteMemoId}
  ///
  /// body에 담긴 필드만 변경된다("미전달 시 변경 없음"). [imageUrl]을
  /// 전달하지 않으려면(사진을 바꾸지 않는 PHOTO 수정) [includeImageUrl]을
  /// false로 둔다 — 이미 서버 R2 키가 아닌 전체 URL을 그대로 되돌려보내면
  /// 안 되므로, 새로 업로드해 R2 키를 새로 받았을 때만 true로 넘긴다.
  Future<ServerBookNoteMemo> patchNoteMemo({
    required int userBookId,
    required int noteMemoId,
    required BookNoteMemoType memoType,
    required int? startPage,
    required int? endPage,
    required String? content,
    required bool isImportant,
    required int sortOrder,
    String? imageUrl,
    bool includeImageUrl = false,
  }) async {
    try {
      final response = await _apiClient.dio.patch<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/memos/$noteMemoId',
        data: {
          'memoType': memoType.dbValue,
          'startPage': startPage,
          'endPage': endPage,
          'content': content,
          'isImportant': isImportant,
          // 다른 메모 사이에 끼워 넣느라 밀린 순서도 이 PATCH로 반영된다.
          'sortOrder': sortOrder,
          if (includeImageUrl) 'imageUrl': imageUrl,
        },
      );
      final data = _unwrapMap(response);
      return ServerBookNoteMemo.fromJson(data);
    } on DioException catch (e) {
      throw _mapError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  /// PATCH /api/me/books/{userBookId}/notes/memos/{noteMemoId} — sortOrder만.
  ///
  /// 순서만 바뀐 메모 전용이다. body에 없는 필드는 서버가 바꾸지 않으므로,
  /// 다른 기기에서 고친 본문을 이 기기의 오래된 값으로 덮어쓰지 않는다.
  Future<ServerBookNoteMemo> patchNoteMemoSortOrder({
    required int userBookId,
    required int noteMemoId,
    required int sortOrder,
  }) async {
    try {
      final response = await _apiClient.dio.patch<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/memos/$noteMemoId',
        data: {'sortOrder': sortOrder},
      );
      final data = _unwrapMap(response);
      return ServerBookNoteMemo.fromJson(data);
    } on DioException catch (e) {
      throw _mapError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  /// PUT /api/me/books/{userBookId}/notes/{noteId}/memos/order
  ///
  /// 노트의 활성 메모 ID **전체**를 새 순서대로 보내면 서버가 sortOrder를
  /// 0부터 다시 매긴다. 일부만 보내거나 다른 기기에서 메모가 추가·삭제돼
  /// 목록이 어긋나면 400으로 아무것도 바꾸지 않는다.
  Future<List<ServerBookNoteMemo>> putNoteMemoOrder({
    required int userBookId,
    required int noteId,
    required List<int> noteMemoIds,
  }) async {
    try {
      final response = await _apiClient.dio.put<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/$noteId/memos/order',
        data: {'noteMemoIds': noteMemoIds},
      );
      final data = _unwrapMap(response);
      return (data['noteMemos'] as List<dynamic>)
          .map(
            (memo) => ServerBookNoteMemo.fromJson(memo as Map<String, dynamic>),
          )
          .toList(growable: false);
    } on DioException catch (e) {
      throw _mapError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  /// DELETE /api/me/books/{userBookId}/notes/memos/{noteMemoId}
  Future<void> deleteNoteMemo({
    required int userBookId,
    required int noteMemoId,
  }) async {
    try {
      await _apiClient.dio.delete<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/memos/$noteMemoId',
      );
    } on DioException catch (e) {
      // 이미 서버에서 지워진 뒤 재시도로 다시 호출된 경우(직전 시도의 응답만
      // 못 받고 실제로는 성공했던 경우 등)도 "지우려는 목표는 달성됨"으로
      // 취급해 성공 처리한다 — 그러지 않으면 dirty가 영원히 풀리지 않는다.
      if (e.response?.statusCode == 404) return;
      throw _mapError(e);
    }
  }

  /// DELETE /api/me/books/{userBookId}/notes/{noteId}
  ///
  /// 노트와 그 소속 메모를 모두 함께 soft delete한다.
  Future<void> deleteNote({
    required int userBookId,
    required int noteId,
  }) async {
    try {
      await _apiClient.dio.delete<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/$noteId',
      );
    } on DioException catch (e) {
      // 이미 서버에서 지워진 뒤 재시도로 다시 호출된 경우도 "지우려는
      // 목표는 달성됨"으로 취급한다([deleteNoteMemo]와 같은 이유).
      if (e.response?.statusCode == 404) return;
      throw _mapError(e);
    }
  }

  /// POST /api/notes/{noteId}/images — 이미지 업로드 후 R2 키 반환.
  ///
  /// **기존 PHOTO 메모의 사진 교체 전용**이다([patchNoteMemo]과 짝) — 새
  /// PHOTO 메모 생성(신규든 기존 노트든)은 [postPhotoNoteMemo] 하나로
  /// 끝나므로 이 API를 거치지 않는다.
  Future<String> uploadImage({required int noteId, required File file}) async {
    try {
      final fileName = file.path.split(Platform.pathSeparator).last;
      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(file.path, filename: fileName),
      });
      final response = await _apiClient.dio.post<Map<String, dynamic>>(
        '/api/notes/$noteId/images',
        data: formData,
      );
      final data = _unwrapMap(response);
      return data['imageUrl'] as String;
    } on DioException catch (e) {
      throw _mapError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  /// POST /api/me/books/{userBookId}/notes/memos/ai
  ///
  /// 사용자가 입력한 긴 텍스트를 AI로 분석해 SUMMARY/QUOTE/THOUGHT 메모
  /// 여러 건을 한 번에 생성한다. [noteId]가 null이면 새 노트를 함께
  /// 생성한다(get-or-create 정책은 [postNoteMemo]와 동일). Gemini 호출에
  /// 수 초~수십 초가 걸릴 수 있어 공통 timeout보다 넉넉한 값을 이 요청에만
  /// 적용한다(전역 설정은 건드리지 않는다).
  Future<({int noteId, List<ServerBookNoteMemo> memos})> postAiMemos({
    required int userBookId,
    required int? noteId,
    required String text,
  }) async {
    try {
      final response = await _apiClient.dio.post<Map<String, dynamic>>(
        '/api/me/books/$userBookId/notes/memos/ai',
        data: {'noteId': noteId, 'text': text},
        options: Options(receiveTimeout: const Duration(seconds: 60)),
      );
      final data = _unwrapMap(response);
      final memos = (data['memos'] as List<dynamic>)
          .map(
            (memo) => ServerBookNoteMemo.fromJson(memo as Map<String, dynamic>),
          )
          .toList(growable: false);
      return (noteId: data['noteId'] as int, memos: memos);
    } on DioException catch (e) {
      throw _mapAiError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  /// GET /api/me/notes/sync/changes — since 이후 변경분만 조회하는 증분 동기화.
  Future<BookNoteSyncChangesResult> getSyncChanges({
    required DateTime since,
  }) async {
    try {
      final response = await _apiClient.dio.get<Map<String, dynamic>>(
        '/api/me/notes/sync/changes',
        queryParameters: {'since': since.toUtc().toIso8601String()},
      );
      final data = _unwrapMap(response);
      return BookNoteSyncChangesResult.fromJson(data);
    } on DioException catch (e) {
      throw _mapError(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('서버 응답 형식이 올바르지 않습니다.', cause: e);
    }
  }

  Map<String, dynamic> _unwrapMap(Response<Map<String, dynamic>> response) {
    final body = response.data;
    if (body == null || body['data'] is! Map<String, dynamic>) {
      throw const ApiException('서버 응답을 처리할 수 없습니다.');
    }
    return body['data'] as Map<String, dynamic>;
  }

  /// AI 메모 생성([postAiMemos]) 전용 오류 메시지. 일반 [_mapError]와
  /// errorCode 분기가 겹치지 않아 별도로 둔다(api-doc
  /// api-me-books-userBookId-notes-memos-ai-post.md의 Error 표).
  ApiException _mapAiError(DioException e) {
    final statusCode = e.response?.statusCode;
    final errorCode = _responseErrorCode(e);
    final message = switch (errorCode) {
      'AI_INPUT_TOO_SHORT' => '내용을 20자 이상 입력해 주세요.',
      'AI_RESPONSE_INVALID' => 'AI가 메모를 생성하지 못했습니다. 다시 시도해 주세요.',
      'USER_BOOK_NOT_FOUND' => '책장에서 이 책을 찾을 수 없습니다.',
      'BOOK_NOTE_NOT_FOUND' => '노트를 찾을 수 없습니다.',
      'AI_PROVIDER_ERROR' => 'AI 서비스에 일시적인 문제가 발생했습니다. 잠시 후 다시 시도해 주세요.',
      'AI_REQUEST_IN_PROGRESS' => '진행 중인 AI 요청이 있습니다. 끝난 뒤 다시 시도해 주세요.',
      'AI_SERVICE_BUSY' => 'AI 요청이 많아 처리하지 못했습니다. 잠시 후 다시 시도해 주세요.',
      _ => switch (statusCode) {
        401 => '인증에 실패했습니다.',
        400 => '입력한 내용을 확인해 주세요.',
        _ => '메모를 생성하지 못했습니다.',
      },
    };
    return ApiException(
      message,
      statusCode: statusCode,
      errorCode: errorCode,
      cause: e,
    );
  }

  ApiException _mapError(DioException e) {
    final statusCode = e.response?.statusCode;
    final errorCode = _responseErrorCode(e);
    if (errorCode == AttachmentLimitErrorCodes.noteImageLimitExceeded) {
      return ApiException(
        _attachmentLimitPolicy.noteImageLimitMessage,
        statusCode: statusCode,
        errorCode: errorCode,
        cause: e,
      );
    }
    final message = switch (statusCode) {
      401 => '인증에 실패했습니다.',
      _ => '요청 처리 중 오류가 발생했습니다.',
    };
    return ApiException(
      message,
      statusCode: statusCode,
      errorCode: errorCode,
      cause: e,
    );
  }

  String? _responseErrorCode(DioException e) {
    final data = e.response?.data;
    return data is Map ? data['errorCode'] as String? : null;
  }
}
