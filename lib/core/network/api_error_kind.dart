import 'package:dio/dio.dart';

import 'api_exception.dart';

/// 화면이 오류 안내 문구를 고르기 위한 실패 종류.
enum ApiErrorKind {
  /// 연결 실패·시간 초과·오프라인 대기.
  network,

  /// 서버 5xx.
  server,

  /// 404.
  notFound,

  /// 403(징계 제한 포함).
  forbidden,

  /// 그 밖의 실패(로컬 조회, 응답 해석 등).
  generic,
}

/// [error]가 어떤 종류의 실패인지 분류한다. [ApiException]이 감싼 원인
/// ([ApiException.cause])과 [DioException.error]를 따라 들어가며, 상태 코드를
/// 연결 종류보다 먼저 본다.
ApiErrorKind classifyApiError(Object? error) {
  final seen = <Object>{};
  Object? current = error;
  for (var depth = 0; depth < 4 && current != null; depth++) {
    if (!seen.add(current)) break;
    switch (current) {
      case ApiException(:final statusCode, :final message, :final cause):
        final byStatus = _fromStatus(statusCode);
        if (byStatus != null) return byStatus;
        // 직전 연결 실패로 잠시 막아 둔 요청은 상태 코드도 원인도 없다.
        if (message == ApiException.offlineMessage) return ApiErrorKind.network;
        current = cause;
      case DioException(:final type, :final response, error: final inner):
        final byStatus = _fromStatus(response?.statusCode);
        if (byStatus != null) return byStatus;
        if (_isConnectionType(type)) return ApiErrorKind.network;
        current = inner;
      default:
        return ApiErrorKind.generic;
    }
  }
  return ApiErrorKind.generic;
}

ApiErrorKind? _fromStatus(int? statusCode) {
  if (statusCode == null) return null;
  if (statusCode == 404) return ApiErrorKind.notFound;
  if (statusCode == 403) return ApiErrorKind.forbidden;
  if (statusCode >= 500) return ApiErrorKind.server;
  return null;
}

bool _isConnectionType(DioExceptionType type) =>
    type == DioExceptionType.connectionError ||
    type == DioExceptionType.connectionTimeout ||
    type == DioExceptionType.sendTimeout ||
    type == DioExceptionType.receiveTimeout;
