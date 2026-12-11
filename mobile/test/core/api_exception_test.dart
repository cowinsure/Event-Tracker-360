import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitelog/core/network/api_exception.dart';

DioException _response(int status, Object? data) {
  final options = RequestOptions(path: '/x');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: options, statusCode: status, data: data),
  );
}

void main() {
  group('ApiException.from', () {
    test('connection problems are transient network errors', () {
      final e = ApiException.from(
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      );
      expect(e, isA<NetworkException>());
      expect(e.isTransient, isTrue);
    });

    test('DRF field errors become a readable message and a field map', () {
      final e = ApiException.from(
        _response(400, {
          'remark': ['A remark is required when changing status.'],
          'photos': 'Completion needs at least one photo as evidence.',
        }),
      );
      expect(e, isA<ValidationException>());
      expect(e.message, contains('Remark: A remark is required'));
      expect((e as ValidationException).fields.keys, containsAll(['remark', 'photos']));
      expect(e.isTransient, isFalse);
    });

    test('detail messages are used as-is', () {
      final e = ApiException.from(_response(403, {'detail': 'Only a team leader can reopen a completed item.'}));
      expect(e, isA<ForbiddenException>());
      expect(e.message, 'Only a team leader can reopen a completed item.');
    });

    test('409 is a conflict, 5xx is transient', () {
      expect(ApiException.from(_response(409, {'detail': 'already approved'})), isA<ConflictException>());
      final server = ApiException.from(_response(502, '<html>bad gateway</html>'));
      expect(server, isA<ServerException>());
      expect(server.isTransient, isTrue);
    });
  });
}
