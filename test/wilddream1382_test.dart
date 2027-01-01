// §1382 (Okami 2027-01-01 11:38 CST, Android build
// §1352–§1375): WildDreamLike leg=hidden
// failed-timeout status=403 with §1372 compiled —
// hidden fetch had no abort and no warm retry.
import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString('blocked', 403);
  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1382 warm retry after hidden timeout, fetch abort', () async {
    final Dio dio = Dio()..httpClientAdapter = _Adapter();
    int calls = 0;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          timeout,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          calls++;
          expect(script, contains('AbortController'));
          expect(timeout, const Duration(seconds: 25));
          if (calls == 1) throw TimeoutException('leg');
          return '{"status":200,"text":"already","signed":true}';
        };
    await wildDreamSetFavorite(
      dio,
      id: 42,
      favorite: true,
      cookie: 'session=fresh',
    );
    expect(calls, 2);
  });

  test('§1382 answered toggle never re-posts', () async {
    final Dio dio = Dio()..httpClientAdapter = _Adapter();
    int calls = 0;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          timeout,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          calls++;
          return '{"status":403,"text":"wall","signed":true}';
        };
    await expectLater(
      wildDreamSetFavorite(dio, id: 42, favorite: true, cookie: 'session=x'),
      throwsA(isA<WildDreamException>()),
    );
    expect(calls, 1);
  });
}
