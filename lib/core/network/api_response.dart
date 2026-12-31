class ApiResponse<T> {
  final bool success;
  final String message;
  final T? data;
  final ApiError? error;

  /// The HTTP status of a call the API answered with an error; null when no
  /// answer came, or one that is not the API's (a proxy's page).
  final int? statusCode;

  ApiResponse({
    required this.success,
    required this.message,
    this.data,
    this.error,
    this.statusCode,
  });

  factory ApiResponse.fromJson(
    Map<String, dynamic> json,
    T Function(dynamic)? fromJsonT, {
    int? statusCode,
  }) {
    return ApiResponse<T>(
      success: json['success'] as bool? ?? false,
      message: json['message'] as String? ?? '',
      data: (json['data'] != null && fromJsonT != null)
          ? fromJsonT(json['data'])
          : null,
      error: json['error'] != null
          ? ApiError.fromJson(json['error'] as Map<String, dynamic>)
          : null,
      statusCode: statusCode,
    );
  }
}

class ApiError {
  final String message;
  final dynamic details;

  ApiError({
    required this.message,
    this.details,
  });

  factory ApiError.fromJson(Map<String, dynamic> json) {
    return ApiError(
      message: json['message'] as String? ?? 'Unknown error',
      details: json['details'],
    );
  }
}
