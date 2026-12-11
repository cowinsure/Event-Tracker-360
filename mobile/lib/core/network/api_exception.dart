import 'package:dio/dio.dart';

/// Every API failure is mapped to one of these before leaving the data layer.
sealed class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  /// Worth retrying later without the user changing anything.
  bool get isTransient => false;

  @override
  String toString() => message;

  static ApiException from(Object error) {
    if (error is ApiException) return error;
    if (error is! DioException) return UnknownApiException(error.toString());
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
      case DioExceptionType.connectionError:
        return const NetworkException();
      case DioExceptionType.cancel:
        return const NetworkException('Request cancelled.');
      case DioExceptionType.badCertificate:
        return const NetworkException('The server certificate is not trusted.');
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        break;
    }
    final response = error.response;
    if (response == null) return const NetworkException();
    final message = extractMessage(response.data);
    return switch (response.statusCode ?? 0) {
      400 => ValidationException(message ?? 'Please check the form.', fieldErrors(response.data)),
      401 => const UnauthorizedException(),
      403 => ForbiddenException(message ?? 'You are not allowed to do this.'),
      404 => NotFoundException(message ?? 'Not found. It may have been removed or you lost access.'),
      409 => ConflictException(message ?? 'Someone else changed this. Refresh and try again.'),
      >= 500 => ServerException(response.statusCode!),
      _ => UnknownApiException(message ?? 'Unexpected response (${response.statusCode}).'),
    };
  }

  /// Flattens DRF error bodies: {"detail": "..."} or {"field": ["msg"]} or ["msg"].
  static String? extractMessage(Object? data) {
    if (data is String && data.isNotEmpty && !data.trimLeft().startsWith('<')) return data;
    if (data is List && data.isNotEmpty) return extractMessage(data.first);
    if (data is Map) {
      if (data['detail'] != null) return extractMessage(data['detail']);
      final parts = <String>[];
      data.forEach((key, value) {
        final msg = extractMessage(value);
        if (msg == null) return;
        parts.add(key == 'non_field_errors' ? msg : '${_label(key.toString())}: $msg');
      });
      return parts.isEmpty ? null : parts.join('\n');
    }
    return null;
  }

  static Map<String, String> fieldErrors(Object? data) {
    if (data is! Map) return const {};
    return {
      for (final e in data.entries)
        if (e.key != 'detail' && extractMessage(e.value) != null) e.key.toString(): extractMessage(e.value)!,
    };
  }

  static String _label(String field) {
    final words = field.replaceAll('_', ' ');
    return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
  }
}

final class NetworkException extends ApiException {
  const NetworkException([super.message = 'No connection to the server. It will retry when you are back online.']);

  @override
  bool get isTransient => true;
}

final class UnauthorizedException extends ApiException {
  const UnauthorizedException([super.message = 'Your session expired. Please sign in again.']);

  @override
  bool get isTransient => true;
}

final class ForbiddenException extends ApiException {
  const ForbiddenException(super.message);
}

final class NotFoundException extends ApiException {
  const NotFoundException(super.message);
}

final class ConflictException extends ApiException {
  const ConflictException(super.message);
}

final class ValidationException extends ApiException {
  const ValidationException(super.message, [this.fields = const {}]);

  final Map<String, String> fields;
}

final class ServerException extends ApiException {
  const ServerException(this.statusCode) : super('The server had a problem ($statusCode). Try again shortly.');

  final int statusCode;

  @override
  bool get isTransient => true;
}

final class UnknownApiException extends ApiException {
  const UnknownApiException(super.message);
}
