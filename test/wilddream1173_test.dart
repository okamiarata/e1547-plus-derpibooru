// §1173 (Okami, 2026-12-29 23:42 CST, PC): WildDream
// like 403 — Dio toggle had no hidden leg.
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1173 walled Dio like confirms in seeded hidden session', () async {
    final _Adapter adapter = _Adapter(
      (options) => ResponseBody.fromString('blocked', 403),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    String? seenPage;
    Map<String, String>? seenSeed;
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, timeout, seedCookies = const {}, seedWebStorage = const {}}) async {
          seenPage = pageUrl;
          seenSeed = seedCookies;
          expect(script, contains('/art/artwork/addfav/artworkid/42'));
          expect(script, contains('favbutton_'));
          return '{"status":200,"text":"1"}';
        };
    await wildDreamSetFavorite(
      dio,
      id: 42,
      favorite: true,
      cookie: 'session=fresh; session=stale; theme=dark',
    );
    expect(seenPage, 'https://www.wilddream.net/Art/view/42');
    // First-wins pair, same as Dio (§1164).
    expect(seenSeed, {'session': 'fresh', 'theme': 'dark'});
    expect(
      adapter.requests.first.headers['cookie'],
      'session=fresh; theme=dark',
    );
  });

  test('§1173 outcome only confirms on site 1/already', () {
    expect(wildDreamToggleHiddenOutcome('{"status":200,"text":"1"}'), 'ok');
    expect(
      wildDreamToggleHiddenOutcome('{"status":200,"text":"already"}'),
      'already',
    );
    expect(
      wildDreamToggleHiddenOutcome('{"status":403,"text":"blocked"}'),
      'failed-status-403',
    );
    expect(wildDreamToggleHiddenOutcome('junk'), 'unconfirmed');
    expect(wildDreamDedupeCookie('a=1; a=2; b=3'), 'a=1; b=3');
  });
}
