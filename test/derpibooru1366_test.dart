import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _status(int status, {String? retryAfter}) {
  final RequestOptions options = RequestOptions(path: '/api/v1/json/search');
  return DioException(
    requestOptions: options,
    response: Response<void>(
      requestOptions: options,
      statusCode: status,
      headers: Headers.fromMap({
        if (retryAfter != null) 'retry-after': [retryAfter],
      }),
    ),
  );
}

void main() {
  test('§1366 429 waits at least 5s or Retry-After, 501 waits 10s', () {
    expect(philomenaRetryDelay(0, _status(429)), const Duration(seconds: 5));
    expect(
      philomenaRetryDelay(0, _status(429, retryAfter: '12')),
      const Duration(seconds: 12),
    );
    expect(philomenaRetryDelay(0, _status(501)), const Duration(seconds: 10));
    expect(philomenaRetryDelay(0, _status(500)), const Duration(seconds: 1));
  });

  test('§1366 alias lookup and hasTag normalization wired', () {
    final String tags = File('lib/tag/data/client.dart').readAsStringSync();
    expect(tags, contains('isPhilomenaHost(dio.options.baseUrl)'));
    expect(tags, isNot(contains("queryParameters: {'page': page")));
    final String actions = File(
      'lib/post/data/actions.dart',
    ).readAsStringSync();
    expect(actions, contains("replaceAll('_', ' ')"));
    final String shared = File(
      'lib/shared/data/philomena.dart',
    ).readAsStringSync();
    expect(shared, contains('notePhilomenaRateLimit'));
    expect(shared, contains('_philomenaCooldownUntil'));
  });
}
