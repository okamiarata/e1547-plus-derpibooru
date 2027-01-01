import 'dart:io';

import 'package:e1547/shared/data/itaku.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1324 (Okami 2026-12-31 18:55 CST, PC build
/// §1310–§1321, captura refused/sign-in: «Y el like
/// no sirve en itaku»): stale saved Bearer 401s the
/// like detail/toggle (feed survives guest-retry,
/// nsfw=0) and the hidden leg's 25 s caller bound
/// abandoned it before desktop readiness + fetches.
void main() {
  test('§1324 hidden caller bound covers readiness+fetches', () {
    expect(itakuLikeHiddenTimeout, const Duration(seconds: 60));
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('timeout(itakuLikeHiddenTimeout)'));
    expect(client, contains('itakuCookieOnlyHeader'));
    expect(client, contains('cookie-only-retry'));
  });

  test('§1324 hidden script retries cookie-only on 401/403', () {
    final String s = itakuLikeHiddenScript(postId: 7, like: true);
    expect(s, contains('detailInit(false)'));
    expect(s, contains('likeInit(false)'));
    expect(s, contains("auth = '';"));
    // Toggle still gated on read state, no double-flip.
    expect(s, contains('liked_by_you'));
  });

  test('§1324 status rides envelope for the log', () {
    expect(itakuLikeHiddenStatus('{"outcome":"no-state","status":401}'), 401);
    expect(itakuLikeHiddenStatus('nope'), 0);
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('remove(itakuCookieOnlyHeader)'));
  });
}
