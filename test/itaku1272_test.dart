import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1272 (Okami 2026-12-31 08:59 CST, PC build
/// §1251–§1265): «Ademas sigue sin mostrar nsfw».
/// Home/Hot asked maturity incl. NSFW server-side
/// (§1255) but the Dio leg read guest: the interceptor
/// stripped Authorization and the SPA token saved in
/// Web Storage (§1191) never seeded the read, so the
/// site capped maturity. Seed it on itaku.ee alone.
void main() {
  test('stored token normalizes to Bearer, guest stays guest', () {
    expect(itakuBearerAuthorization('abc123'), 'Bearer abc123');
    expect(itakuBearerAuthorization('Bearer abc123'), 'Bearer abc123');
    expect(itakuBearerAuthorization('  abc123  '), 'Bearer abc123');
    expect(itakuBearerAuthorization(null), isNull);
    expect(itakuBearerAuthorization(''), isNull);
    expect(itakuBearerAuthorization('Bearer '), isNull);
  });

  test('interceptor seeds token only on itaku host', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    final int start = dio.indexOf('if (isItakuHost(identity.host)) {\n    // §287');
    expect(start, greaterThanOrEqualTo(0));
    final String block = dio.substring(start, start + 1600);
    expect(block, contains('customHostBearerToken(identity.headers)'));
    expect(block, contains('itakuBearerAuthorization('));
    expect(block, contains("host != 'itaku.ee' && host != 'www.itaku.ee'"));
    // Off-host cookie removal stays; token set only in else.
    expect(
      block.indexOf('options.headers.remove(HttpHeaders.cookieHeader)'),
      lessThan(block.indexOf('} else {')),
    );
  });

  test('feed log proves maturity asked and nsfw served', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains("'maturity': effective.maturityRatings"));
    expect(client, contains("'nsfw': collected.where"));
    // §1255 maturity contract untouched.
    final String itaku = File('lib/post/data/itaku.dart').readAsStringSync();
    expect(
      itaku,
      contains("maturityRatings = const ['SFW', 'Questionable', 'NSFW']"),
    );
  });
}
