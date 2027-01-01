// §1390 (Okami 2027-01-01 14:07 CST, PC build
// §1352–§1375): WildDreamLike leg=hidden outcome=ok
// status=403 yet the like errored — `1` was trusted
// with no state proof and the log status was Dio's.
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

  test('§1390 unverified 1 is not ok, verified 1 is', () async {
    final Dio dio = Dio()..httpClientAdapter = _Adapter();
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          timeout,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          expect(script, contains('DOMParser'));
          expect(script, contains('verified'));
          expect(script, contains('favState'));
          return '{"status":200,"text":"1","signed":true,'
              '"verified":false,"verifyStatus":200}';
        };
    await expectLater(
      wildDreamSetFavorite(dio, id: 42, favorite: true, cookie: 's=x'),
      throwsA(isA<WildDreamException>()),
    );
    expect(
      wildDreamToggleHiddenOutcome(
        '{"status":200,"text":"1","verified":false}',
      ),
      'failed-verify',
    );
    expect(
      wildDreamToggleHiddenOutcome(
        '{"status":200,"text":"1","verified":true}',
      ),
      'ok',
    );
    expect(
      wildDreamToggleHiddenOutcome(
        '{"status":200,"text":"already","verified":true}',
      ),
      'already',
    );
    final env = wildDreamToggleHiddenEnvelope(
      '{"status":200,"text":"1","verified":true,"verifyStatus":200}',
    );
    expect(env.status, 200);
    expect(env.verified, isTrue);
    expect(env.verifyStatus, 200);
  });

  test('§1390 verified toggle succeeds', () async {
    final Dio dio = Dio()..httpClientAdapter = _Adapter();
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          timeout,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async =>
            '{"status":200,"text":"1","signed":true,'
            '"verified":true,"verifyStatus":200}';
    await wildDreamSetFavorite(dio, id: 42, favorite: true, cookie: 's=x');
  });
}
