import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DNS and unreachable failures are network errors', () {
    final DioException dns = DioException(
      requestOptions: RequestOptions(path: '/posts.json'),
      type: DioExceptionType.unknown,
      error:
          'NetworkClientException: net::ERR_NAME_NOT_RESOLVED, '
          'uri=https://e621.net/posts.json',
    );
    expect(isNetworkError(dns), isTrue);
    expect(networkErrorMessage(dns, host: 'e621.net'), contains('network/DNS'));
    expect(
      networkErrorMessage(dns, host: 'e621.net'),
      isNot(contains('removed')),
    );
    expect(
      isNetworkError(
        const SocketException("Failed host lookup: 'static1.e621.net'"),
      ),
      isTrue,
    );
    expect(
      isNetworkError(
        DioException(
          requestOptions: RequestOptions(path: '/posts/1'),
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: RequestOptions(path: '/posts/1'),
            statusCode: 404,
          ),
        ),
      ),
      isFalse,
    );
  });
}
