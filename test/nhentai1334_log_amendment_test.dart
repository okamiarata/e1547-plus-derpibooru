import 'dart:convert';
import 'dart:io';

import 'package:e1547/post/data/nhentai.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1334 log amendment (Okami 2026-12-31 19:31 CST,
/// PC build §1310–§1321): like/Favorites 401 in every
/// leg with access_token + refresh_token present,
/// still 401 after SessionDetect ready + not-saved;
/// hijack-recovered looped five-plus times.
String _jwt(int exp) {
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'exp': exp})}.sig';
}

void main() {
  final DateTime now = DateTime.utc(2027);
  final int nowSeconds = now.millisecondsSinceEpoch ~/ 1000;

  test('§1334 token state names expired vs valid, no value', () {
    expect(
      nhentaiTokenState('access_token=${_jwt(nowSeconds - 60)}', now: now),
      'expired',
    );
    expect(
      nhentaiTokenState('access_token=${_jwt(nowSeconds + 3600)}', now: now),
      'valid',
    );
    expect(nhentaiTokenState('age_verified=1', now: now), 'absent');
    expect(nhentaiTokenState('access_token=opaque', now: now), 'unknown');
    expect(nhentaiTokenState(null, now: now), 'absent');
  });

  test('§1334 logs carry token state, hijack loop capped', () {
    final String nhentai = File(
      'lib/post/data/nhentai.dart',
    ).readAsStringSync();
    expect(nhentai, contains(r'token=${nhentaiTokenState(cookie)}'));
    final String webview = File(
      'lib/shared/widget/inline_desktop_webview.dart',
    ).readAsStringSync();
    expect(webview, contains('outcome=hijack-recovered recoveries='));
    expect(
      webview,
      contains('recoveries >= 3 ? widget.initialUrl : lastAllowed()'),
    );
  });
}
