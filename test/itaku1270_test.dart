import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1270 (Okami 2026-12-31 01:23 CST, PC build
/// §1251–§1265): Itaku Hot Failed rate-limiting,
/// Home slow to load.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.statuses, {this.retryAfter});

  final List<int> statuses;
  final String? retryAfter;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final int status = statuses[calls.clamp(0, statuses.length - 1)];
    calls++;
    return ResponseBody.fromString(
      jsonEncode(status == 200 ? {'ok': true} : {'detail': 'slow down'}),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        if (retryAfter != null) 'retry-after': [retryAfter!],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(itakuResetRateLimitCooldown);
  tearDown(itakuResetRateLimitCooldown);
  test('429 waits Retry-After and retries the GET', () async {
    final _Adapter adapter = _Adapter([429, 200], retryAfter: '3');
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Duration> waits = [];
    final Object? data = await itakuApi(
      dio,
      '/api/galleries/images/',
      rateLimitWait: (d) async => waits.add(d),
    );
    expect((data as Map)['ok'], isTrue);
    expect(adapter.calls, 2);
    expect(waits, [const Duration(seconds: 3)]);
  });

  test('persistent 429 throws with status 429, bounded', () async {
    final _Adapter adapter = _Adapter([429], retryAfter: '1');
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await expectLater(
      itakuApi(dio, '/api/galleries/images/', rateLimitWait: (_) async {}),
      throwsA(isA<ItakuException>().having((e) => e.status, 'status', 429)),
    );
    expect(adapter.calls, 3);
  });

  test('long Retry-After is honest, never waited inline', () async {
    final _Adapter adapter = _Adapter([429], retryAfter: '120');
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await expectLater(
      itakuApi(dio, '/api/galleries/images/', rateLimitWait: (_) async {}),
      throwsA(
        isA<ItakuException>()
            .having((e) => e.status, 'status', 429)
            .having((e) => e.message, 'message', contains('120 seconds')),
      ),
    );
    expect(adapter.calls, 1);
    expect(
      itakuRetryAfterSeconds({
        'Retry-After': ['7'],
      }),
      7,
    );
    expect(itakuRetryAfterSeconds(const {}), isNull);
  });

  test('shared cooldown: parallel leg spends no request', () async {
    // Log 2026-12-31 01:24 CST: Hot failed 4x and Home
    // page 3 once inside ~5 s while limited.
    DateTime now = DateTime.utc(2026, 12, 31, 7, 22);
    Future<void> advance(Duration d) async => now = now.add(d);
    final _Adapter limited = _Adapter([429], retryAfter: '120');
    final Dio dio = Dio()..httpClientAdapter = limited;
    await expectLater(
      itakuApi(
        dio,
        '/api/galleries/images/',
        rateLimitWait: advance,
        rateLimitNow: () => now,
      ),
      throwsA(isA<ItakuException>().having((e) => e.status, 's', 429)),
    );
    expect(limited.calls, 1);
    // A second leg inside the cooldown fails honestly
    // without another request to the limited site.
    await expectLater(
      itakuApi(
        dio,
        '/api/galleries/images/',
        rateLimitWait: advance,
        rateLimitNow: () => now,
      ),
      throwsA(
        isA<ItakuException>()
            .having((e) => e.status, 's', 429)
            .having((e) => e.message, 'm', contains('seconds')),
      ),
    );
    expect(limited.calls, 1);
    // After the cooldown lapses the next GET goes out.
    now = now.add(const Duration(seconds: 121));
    final _Adapter ok = _Adapter([200]);
    final Object? data = await itakuApi(
      Dio()..httpClientAdapter = ok,
      '/api/galleries/images/',
      rateLimitWait: advance,
      rateLimitNow: () => now,
    );
    expect((data as Map)['ok'], isTrue);
    expect(ok.calls, 1);
  });

  test('short shared cooldown is waited, not hammered', () async {
    DateTime now = DateTime.utc(2026, 12, 31, 7, 22);
    final List<Duration> waits = [];
    Future<void> advance(Duration d) async {
      waits.add(d);
      now = now.add(d);
    }

    final _Adapter adapter = _Adapter([429, 200], retryAfter: '3');
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await itakuApi(
      dio,
      '/api/galleries/images/',
      rateLimitWait: advance,
      rateLimitNow: () => now,
    );
    expect(adapter.calls, 2);
    expect(waits, [const Duration(seconds: 3)]);
  });
}
