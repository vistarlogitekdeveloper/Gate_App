class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final dynamic data;

  ApiException(this.message, {this.statusCode, this.data});

  @override
  String toString() => 'ApiException: $message (Status: $statusCode)';
}

class UnauthorizedException extends ApiException {
  UnauthorizedException([super.message = 'Unauthorized', dynamic data])
      : super(statusCode: 401, data: data);
}

class NetworkException extends ApiException {
  NetworkException([super.message = 'No Internet Connection']);
}

class ServerException extends ApiException {
  ServerException(
      [super.message = 'Server validation failed',
      dynamic data,
      int? statusCode])
      : super(statusCode: statusCode, data: data);
}

/// The server answered and said no; [message] is its reason, which can be
/// shown. Without an answer there is only a technical text. Reads like the
/// plain Exception it stands in for.
class RefusedException implements Exception {
  RefusedException(this.message, {this.statusCode, this.details});

  final String message;
  final int? statusCode;

  /// `error.details` of the answer, e.g. `{code: MATERIAL_BLOCKED}`.
  final Object? details;

  @override
  String toString() => 'Exception: $message';
}

/// The server's own no, by [status] and `error.details`. No answer, signed out,
/// too busy, still at it, broken down: those say nothing about what was sent,
/// which may be sent again.
bool isRefusal(int? status, Object? details) =>
    status != null &&
    status >= 400 &&
    status < 500 &&
    !const {401, 408, 425, 429}.contains(status) &&
    !(details is Map && details['code'] == 'SAVE_IN_PROGRESS');
