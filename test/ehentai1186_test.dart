import 'dart:io';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1186 E-Hentai capture opens forum login', () {
    test('initial URL is forum login, never gallery index', () {
      expect(ehentaiCaptureInitialUrl(), ehentaiLoginUrl);
      expect(ehentaiCaptureInitialUrl(), contains('forums.e-hentai.org'));
      expect(ehentaiCaptureInitialUrl(), contains('act=Login'));
      expect(ehentaiCaptureInitialUrl(), isNot('https://e-hentai.org/'));
      expect(ehentaiCaptureInitialUrl(), isNot('https://exhentai.org/'));
    });

    test('desktop and mobile capture use the shared helper', () {
      final desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      final mobile = File(
        'lib/identity/widget/session.dart',
      ).readAsStringSync();
      expect(desktop, contains('ehentaiCaptureInitialUrl()'));
      expect(desktop, contains('isEhentaiFamilyHost(identity.host)'));
      expect(mobile, contains('ehentaiCaptureInitialUrl()'));
    });

    test('login form never lights Confirm, forum proof does', () {
      const cookies = {'ipb_member_id': '1', 'ipb_pass_hash': 'x'};
      expect(
        ehentaiCaptureSessionReady(
          cookies: cookies,
          pageHtml: '<input type="password"> Log in',
          pageUrl: ehentaiLoginUrl,
          host: 'e-hentai.org',
        ),
        isFalse,
      );
      expect(
        ehentaiCaptureSessionReady(
          cookies: cookies,
          pageHtml: 'Logged in as someone Log out My Controls',
          pageUrl: 'https://forums.e-hentai.org/',
          host: 'e-hentai.org',
        ),
        isTrue,
      );
      // Guest cookies never light Confirm.
      expect(
        ehentaiCaptureSessionReady(
          cookies: const {},
          pageHtml: 'Front Page Popular Watched Favorites',
          pageUrl: 'https://e-hentai.org/',
          host: 'e-hentai.org',
        ),
        isFalse,
      );
    });
  });
}
