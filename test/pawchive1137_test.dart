import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1137: Pawchive false session on Login/home guest
/// (AliExpress popup) + adblock in web session.
void main() {
  bool ready(String page, {String url = 'https://pawchive.pw/login'}) =>
      customHostCaptureSessionReady(
        cookies: const {'session_id': 'guest'},
        pageHtml: page,
        pageUrl: url,
        host: 'https://pawchive.pw',
        expectedUsername: 'okamiarata',
      );

  test('§1137 Login page never lights', () {
    expect(
      ready(
        'Random Posts Search DMs Popular Hash Lookup Tags '
        'Importer Import FAQ Account Register Login Community '
        'Login Register! Username: Password: Login '
        'https://pawchive.pw/account https://pawchive.pw/messages',
      ),
      isFalse,
    );
  });

  test('§1137 home guest never lights, every open', () {
    expect(
      ready(
        'Artists Posts Search DMs Account Register Login '
        'https://pawchive.pw/account',
        url: 'https://pawchive.pw/',
      ),
      isFalse,
    );
  });

  test('§1137 alien popup page never proves Pawchive', () {
    expect(
      ready('Logout okamiarata', url: 'https://www.aliexpress.com/item/1'),
      isFalse,
    );
  });

  test('§1137 real signed-in still lights', () {
    expect(
      ready('Artists Posts okamiarata Logout', url: 'https://pawchive.pw/'),
      isTrue,
    );
    expect(
      ready('Artists Posts Logout Log in', url: 'https://pawchive.pw/'),
      isTrue,
    );
  });

  test('§1137 adblock script blocks alien popups, keeps captcha', () {
    final String script = captureAdblockScript('https://pawchive.pw');
    expect(script, contains('window.open'));
    expect(script, contains('pawchive.pw'));
    expect(script, contains('challenges.cloudflare.com'));
    expect(script, contains('hcaptcha.com'));
    expect(script, isNot(contains('aliexpress')));
    for (final String path in const [
      'lib/identity/widget/desktop_session.dart',
      'lib/account/widget/cookie.dart',
      'lib/studio/widget/streaming_sources.dart',
    ]) {
      expect(
        File(path).readAsStringSync(),
        contains('captureAdblockScript'),
        reason: path,
      );
    }
  });
}
