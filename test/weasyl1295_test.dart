import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/weasyl.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1295 (Okami 2026-12-31 12:24 CST, PC build
// §1276–§1285): Linpx/Inkbunny/Pixiv Fiction search
// fine, Weasyl alone answered 429.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.statuses, {this.retryAfter, this.html = false});

  final List<int> statuses;
  final String? retryAfter;
  final bool html;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final int status = statuses[calls.clamp(0, statuses.length - 1)];
    calls++;
    final RegExpMatch? submission = RegExp(
      r'/api/submissions/(\d+)/view',
    ).firstMatch(options.path);
    return ResponseBody.fromString(
      html
          ? '<html></html>'
          : jsonEncode(
              submission == null
                  ? {'ok': status == 200}
                  : {
                      'submitid': int.parse(submission.group(1)!),
                      'subtype': 'literary',
                      'title': 'Writing',
                      'media': <String, Object?>{},
                    },
            ),
      status,
      headers: {
        Headers.contentTypeHeader: [
          html ? 'text/html' : Headers.jsonContentType,
        ],
        if (retryAfter != null) 'retry-after': [retryAfter!],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(weasylResetRateLimitCooldown);
  tearDown(weasylResetRateLimitCooldown);

  test('API GET 429 waits Retry-After and retries', () async {
    final _Adapter adapter = _Adapter([429, 200], retryAfter: '3');
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Duration> waits = [];
    final Object? data = await weasylApi(
      dio,
      '/api/submissions/frontpage',
      rateLimitWait: (d) async => waits.add(d),
    );
    expect((data as Map)['ok'], isTrue);
    expect(adapter.calls, 2);
    expect(waits, [const Duration(seconds: 3)]);
  });

  test('web search 429 retries, persistent stays bounded 429', () async {
    final _Adapter adapter = _Adapter([429, 200], retryAfter: '2', html: true);
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Duration> waits = [];
    final page = await weasylWebSearch(
      dio,
      'beastars',
      rateLimitWait: (d) async => waits.add(d),
    );
    expect(page.posts, isEmpty);
    expect(adapter.calls, 2);
    expect(waits, [const Duration(seconds: 2)]);

    weasylResetRateLimitCooldown();
    final _Adapter limited = _Adapter([429], retryAfter: '1', html: true);
    final Dio dio2 = Dio()..httpClientAdapter = limited;
    await expectLater(
      weasylWebSearch(dio2, 'beastars', rateLimitWait: (_) async {}),
      throwsA(isA<WeasylException>().having((e) => e.status, 's', 429)),
    );
    expect(limited.calls, 3);
  });

  // Log 2026-12-31 12:25 CST: web search ids=63 ok,
  // enrichment burst 51 API 429s, posts collapsed to 12.
  test('enrichment stops launching batches on first 429', () async {
    final _Adapter adapter = _Adapter([200, 200, 200, 429]);
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final posts = await weasylEnrichIds(dio, [
      for (int id = 1; id <= 12; id++) id,
    ]);
    expect(posts, hasLength(3));
    // First batch ok, second batch limited, rest untouched.
    expect(adapter.calls, 6);
  });

  test('enrichment burst halved, cooldown shared', () {
    final String post = File('lib/post/data/weasyl.dart').readAsStringSync();
    expect(post, contains('start += 3'));
    expect(post, contains('weasylRateLimitGate'));
    expect(
      weasylRetryAfterSeconds({
        'Retry-After': ['7'],
      }),
      7,
    );
    expect(weasylRetryAfterSeconds(const {}), isNull);
  });
}
