import 'dart:io';

import 'package:e1547/post/data/nhentai.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1333 session cookie merges duplicated jar keys', () {
    // Stale guest jar under `Cookie`, just-saved signed
    // jar under `cookie`: first-match read hid the
    // access_token from Favorites/heart.
    final String? cookie = nhentaiSessionCookie({
      'Cookie': 'age_verified=1; access_token=stale',
      'cookie': 'access_token=fresh; refresh_token=fresh',
    });
    expect(nhentaiAccessToken(cookie), 'fresh');
    expect(cookie, contains('age_verified=1'));
    expect(cookie, contains('refresh_token=fresh'));
    expect(nhentaiSessionCookie(null), isNull);
    expect(nhentaiSessionCookie({'cookie': '  '}), isNull);
  });

  test('§1333 adblock sweeps banner ads and late-src widgets', () {
    final String script = captureAdblockScript('nhentai.net');
    expect(script, contains("querySelectorAll('img[src]')"));
    expect(script, contains("querySelectorAll('a[href]')"));
    expect(script, contains("a.target === '_blank'"));
    expect(script, contains('attributes: true'));
    expect(script, contains("attributeFilter: ['src', 'href']"));
    // Login/captcha hosts stay allowed.
    expect(script, contains('accounts.google.com'));
    expect(script, contains('challenges.cloudflare.com'));
  });

  test('§1333 hijack check is not starved by ad bursts', () {
    final String source = File(
      'lib/shared/widget/inline_desktop_webview.dart',
    ).readAsStringSync();
    expect(source, contains('if (_refusedCheck?.isActive ?? false) return;'));
    expect(source, isNot(contains('_refusedCheck?.cancel();\n    _refusedCheck = Timer')));
  });
}
