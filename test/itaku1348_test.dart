import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1348 (Okami 2026-12-31 20:58 CST, PC build
/// §1322–§1343): «itaku ya carga bien home, hot y
/// favoritos pero sigue sin mostrar nsfw» + log
/// nsfw=0, like 401 cookie-only and hidden. Itaku's
/// scheme is DRF `Token <key>`, never Bearer.
void main() {
  test('§1348 token scheme, quotes and prefixes normalized', () {
    expect(itakuTokenAuthorization('abc123'), 'Token abc123');
    expect(itakuTokenAuthorization('"abc123"'), 'Token abc123');
    expect(itakuTokenAuthorization('Bearer abc123'), 'Token abc123');
    expect(itakuTokenAuthorization('Token abc123'), 'Token abc123');
    expect(itakuTokenAuthorization(null), isNull);
    expect(itakuTokenAuthorization('Token'), isNull);
  });

  test('§1348 hidden like/starred scripts send Token, never Bearer', () {
    final String like = itakuLikeHiddenScript(postId: 1, like: true);
    final String starred = itakuStarredHiddenScript(
      'https://itaku.ee/api/galleries/images/',
    );
    expect(like, contains("'Token ' + m[0]"));
    expect(starred, contains("'Token ' + m[0]"));
    expect(like, isNot(contains("'Bea" + 'rer ')));
    expect(starred, isNot(contains("'Bea" + 'rer ')));
    expect(starred, contains("auth: auth ? 'token' : 'none'"));
  });

  test('§1348 dio interceptor uses Token helper; log names auth', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('itakuTokenAuthorization('));
    expect(dio, isNot(contains('itakuBearerAuthorization(')));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains(r'auth=${hidden.auth}'));
  });
}
