import 'dart:convert';

import 'package:dio/dio.dart';
import 'api_exceptions.dart';
import 'api_response.dart';
import 'retry_interceptor.dart';

/// For a file: it takes as long as the line needs, not the 15 seconds that do
/// for everything else.
Options fileUpload() => Options(
      sendTimeout: const Duration(seconds: 60),
      receiveTimeout: const Duration(seconds: 60),
    );

class ApiClient {
  final Dio _dio;

  ApiClient(this._dio);

  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    T Function(dynamic)? fromJsonT,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      return ApiResponse.fromJson(response.data, fromJsonT);
    } catch (e) {
      return _handleError<T>(e);
    }
  }

  Future<Map<String, dynamic>> getRaw(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      throw Exception('Unexpected response format');
    } on DioException catch (e) {
      throw Exception(_extractErrorMessage(e));
    } catch (e) {
      throw Exception(e.toString());
    }
  }

  /// A read that ends up in a file. It is waited for as long as [wait], and then
  /// not asked for again, unless [again]: a small part of the file. Throws a
  /// [RefusedException] with the server's reason, or a [NetworkException]; the
  /// message of either can be shown.
  Future<Map<String, dynamic>> getForFile(
    String path, {
    Map<String, dynamic>? queryParameters,
    required Duration wait,
    bool again = false,
  }) async {
    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParameters,
        options: Options(
          receiveTimeout: wait,
          extra: {if (!again) RetryInterceptor.onceKey: true},
        ),
      );
      final body = response.data;
      if (body is Map<String, dynamic>) {
        if (body['success'] == true) return body;
        throw RefusedException((body['message'] ?? '').toString());
      }
    } on DioException catch (e) {
      if (e.response?.data is Map) throw RefusedException(_extractErrorMessage(e));
    }
    throw NetworkException('The server could not be reached, or did not answer in time. '
        'Check the connection and try again.');
  }

  Future<Map<String, dynamic>> postRaw(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Options? options,
  }) async {
    try {
      final response = await _dio.post(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        options: options,
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      throw Exception('Unexpected response format');
    } on DioException catch (e) {
      final message = _extractErrorMessage(e);
      final body = e.response?.data;
      if (body is! Map) throw Exception(message);
      final error = body['error'];
      throw RefusedException(message,
          statusCode: e.response?.statusCode, details: error is Map ? error['details'] : null);
    } catch (e) {
      throw Exception(e.toString());
    }
  }

  Future<Map<String, dynamic>> putRaw(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.put(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      throw Exception('Unexpected response format');
    } on DioException catch (e) {
      throw Exception(_extractErrorMessage(e));
    } catch (e) {
      throw Exception(e.toString());
    }
  }

  Future<ApiResponse<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic)? fromJsonT,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.post(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      return ApiResponse.fromJson(response.data, fromJsonT);
    } catch (e) {
      return _handleError<T>(e);
    }
  }

  Future<Map<String, dynamic>> patchRaw(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.patch(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      throw Exception('Unexpected response format');
    } on DioException catch (e) {
      throw Exception(_extractErrorMessage(e));
    } catch (e) {
      throw Exception(e.toString());
    }
  }

  Future<Map<String, dynamic>> deleteRaw(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.delete(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      if (response.data is Map<String, dynamic>) {
        return response.data as Map<String, dynamic>;
      }
      throw Exception('Unexpected response format');
    } on DioException catch (e) {
      throw Exception(_extractErrorMessage(e));
    } catch (e) {
      throw Exception(e.toString());
    }
  }

  /// POST that answers with a file (e.g. a PDF): its bytes. An error answer
  /// is still JSON, read from the bytes for its message.
  Future<List<int>> postBytes(String path, {dynamic data}) async {
    try {
      final response = await _dio.post<List<int>>(
        path,
        data: data,
        options: Options(responseType: ResponseType.bytes),
      );
      return response.data ?? const [];
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is List<int>) {
        try {
          final json = jsonDecode(utf8.decode(body));
          if (json is Map && json['message'] != null) throw Exception(json['message'].toString());
        } on FormatException catch (_) {}
      }
      throw Exception(_extractErrorMessage(e));
    }
  }

  /// Pulls the most useful, human-readable message out of a [DioException].
  /// Servers in this app return an envelope shaped like:
  /// `{ "success": false, "message": "...", "error": { "message": "..." } }`
  /// even on non-2xx responses. Prefer that over Dio's stringified type.
  String _extractErrorMessage(DioException e) {
    final body = e.response?.data;
    if (body is Map<String, dynamic>) {
      final err = body['error'];
      if (err is Map && err['message'] != null) {
        final m = err['message'].toString().trim();
        if (m.isNotEmpty) return m;
      }
      final msg = body['message'];
      if (msg != null) {
        final m = msg.toString().trim();
        if (m.isNotEmpty) return m;
      }
    }
    if (body is String && body.trim().isNotEmpty) return body.trim();
    return e.message ?? 'Network error occurred';
  }

  Future<ApiResponse<T>> patch<T>(
    String path, {
    dynamic data,
    T Function(dynamic)? fromJsonT,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.patch(
        path,
        data: data,
        cancelToken: cancelToken,
      );
      return ApiResponse.fromJson(response.data, fromJsonT);
    } catch (e) {
      return _handleError<T>(e);
    }
  }

  ApiResponse<T> _handleError<T>(dynamic error) {
    if (error is DioException) {
      if (error.response?.data != null &&
          error.response?.data is Map<String, dynamic>) {
        try {
          return ApiResponse.fromJson(
              error.response!.data as Map<String, dynamic>, null,
              statusCode: error.response!.statusCode);
        } catch (_) {}
      }
      return ApiResponse<T>(
        success: false,
        message: error.message ?? 'Network error occurred',
        error: ApiError(
            message: error.message ?? 'Unknown error',
            details: error.type.toString()),
      );
    }
    return ApiResponse<T>(
      success: false,
      message: 'An unexpected error occurred',
      error: ApiError(message: error.toString()),
    );
  }
}
