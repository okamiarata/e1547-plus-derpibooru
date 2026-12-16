import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeItchAdapter implements HttpClientAdapter {
  int requests = 0;
  int active = 0;
  int maxActive = 0;
  bool rateLimited = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    active++;
    if (active > maxActive) maxActive = active;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    active--;
    if (rateLimited) {
      return ResponseBody.fromString(
        'slow down',
        429,
        headers: {
          'retry-after': ['42'],
        },
      );
    }
    return ResponseBody.fromString('<html>${options.uri}</html>', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('§529 itch.io 429 request gate', () {
    late _FakeItchAdapter adapter;
    late Dio dio;

    setUp(() {
      debugResetItchRequestGate();
      adapter = _FakeItchAdapter();
      dio = Dio()..httpClientAdapter = adapter;
    });

    test('identical GETs dedupe in flight and then cache', () async {
      final List<String> pages = await Future.wait([
        itchHtmlGet(dio, 'https://itch.io/games'),
        itchHtmlGet(dio, 'https://itch.io/games'),
        itchHtmlGet(dio, 'https://itch.io/games'),
      ]);
      expect(pages.toSet().length, 1);
      expect(adapter.requests, 1);
      await itchHtmlGet(dio, 'https://itch.io/games');
      expect(adapter.requests, 1, reason: 'served from cache');
      await itchHtmlGet(dio, 'https://itch.io/tools');
      expect(adapter.requests, 2);
    });

    test('requests are serialized, never a parallel burst', () async {
      await Future.wait([
        itchHtmlGet(dio, 'https://itch.io/games?page=1'),
        itchHtmlGet(dio, 'https://itch.io/games?page=2'),
        itchHtmlGet(dio, 'https://itch.io/games?page=3'),
      ]);
      expect(adapter.requests, 3);
      expect(adapter.maxActive, 1);
    });

    test('429 cools down, fails fast honestly, cache still opens', () async {
      await itchHtmlGet(dio, 'https://itch.io/games');
      expect(adapter.requests, 1);
      adapter.rateLimited = true;
      await expectLater(
        itchHtmlGet(dio, 'https://itch.io/tools'),
        throwsA(
          isA<ItchException>().having(
            (e) => e.message,
            'message',
            allOf(contains('429'), contains('Wait about'), contains('Retry')),
          ),
        ),
      );
      final int afterLimit = adapter.requests;
      await expectLater(
        itchHtmlGet(dio, 'https://itch.io/comics'),
        throwsA(isA<ItchException>()),
      );
      expect(
        adapter.requests,
        afterLimit,
        reason: 'cooldown must not hit the network again',
      );
      final String cached = await itchHtmlGet(dio, 'https://itch.io/games');
      expect(cached, contains('itch.io/games'));
      expect(adapter.requests, afterLimit);
    });

    test('img.itch.zone covers carry Referer and browser UA', () {
      final Map<String, String>? headers = mediaHttpHeaders(
        'https://img.itch.zone/abc/315x250%23c/cover.png',
      );
      expect(headers?['Referer'], 'https://itch.io/');
      expect(headers?['User-Agent'], contains('Mozilla/5.0'));
    });
  });
}
