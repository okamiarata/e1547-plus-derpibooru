import 'dart:io';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1166 Inkbunny PC session detection', () {
    // Probe-shaped page: innerText + absolute hrefs + hidden ids.
    const probePage =
        'ACCOUNT POST Welcome to Inkbunny! Popular '
        'https://inkbunny.net/submissionsunread_process.php '
        'https://inkbunny.net/SomeOne general-global_token';
    test('signed probe page proves, guest does not', () {
      expect(
        inkbunnyCaptureSessionReady(
          cookies: const {'sess': 'x'},
          pageHtml: probePage,
          expectedUsername: 'someone',
        ),
        isTrue,
      );
      expect(
        inkbunnyCaptureSessionReady(
          cookies: const {'sess': 'x'},
          pageHtml: 'Login Register https://inkbunny.net/login.php',
          expectedUsername: 'someone',
        ),
        isFalse,
      );
      // No cookie never lights Confirm.
      expect(
        inkbunnyCaptureSessionReady(
          cookies: const {},
          pageHtml: probePage,
          expectedUsername: 'someone',
        ),
        isFalse,
      );
    });
    test('desktop reads outerHTML twin, probe carries hidden ids', () {
      final desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      final uses = desktop.substring(
        desktop.indexOf('bool get _usesWebStorageProof'),
      );
      expect(
        uses.substring(0, uses.indexOf(';')),
        isNot(contains('isInkbunnyHost')),
      );
      expect(
        customHostCaptureProbeScript,
        contains('input[type="hidden"][id]'),
      );
    });
    test('seed never plants www+apex session twins', () {
      // §1166 amendment 23:04 CST Invalid request: duplicate
      // sess twins make the token judge against the other.
      expect(
        captureSeedDomains(
          signInUrl: inkbunnyLoginUrl,
          captureUrls: const [
            'https://www.inkbunny.net',
            'https://inkbunny.net',
          ],
        ),
        ['inkbunny.net'],
      );
      expect(
        captureSeedDomains(
          signInUrl: 'https://www.furaffinity.net/login/',
          captureUrls: const [
            'https://furaffinity.net',
            'https://www.furaffinity.net',
          ],
        ),
        ['www.furaffinity.net'],
      );
      // Distinct family hosts keep their own seed.
      expect(
        captureSeedDomains(
          signInUrl: 'https://accounts.pixiv.net/login',
          captureUrls: const [
            'https://accounts.pixiv.net',
            'https://www.pixiv.net',
            'https://www.fanbox.cc',
          ],
        ),
        ['accounts.pixiv.net', 'www.pixiv.net', 'www.fanbox.cc'],
      );
      for (final path in [
        'lib/identity/widget/desktop_session.dart',
        'lib/account/widget/cookie.dart',
      ]) {
        expect(
          File(path).readAsStringSync(),
          contains('captureSeedDomains'),
          reason: path,
        );
      }
    });
    test('invalid request page detected, fresh login not', () {
      const error =
          'Error Invalid request. Did you login/logout after '
          'loading the previous page? Destination URI: '
          './login_process.php';
      expect(inkbunnyCaptureInvalidRequest(pageHtml: error), isTrue);
      expect(
        inkbunnyCaptureInvalidRequest(
          pageHtml: 'Login Username Password',
          pageUrl: inkbunnyLoginUrl,
        ),
        isFalse,
      );
      for (final path in [
        'lib/identity/widget/desktop_session.dart',
        'lib/account/widget/cookie.dart',
      ]) {
        final source = File(path).readAsStringSync();
        expect(source, contains('inkbunnyCaptureInvalidRequest'), reason: path);
        expect(source, contains('outcome=invalid-request'), reason: path);
      }
      // Windows seeds before the one sign-in load.
      final inline = File(
        'lib/shared/widget/inline_desktop_webview.dart',
      ).readAsStringSync();
      expect(inline, contains("'about:blank'"));
    });
    test('stored session reopens seeded home, guest login page', () {
      expect(
        inkbunnyCaptureInitialUrl(hasStoredSession: true),
        inkbunnyBaseUrl,
      );
      expect(
        inkbunnyCaptureInitialUrl(hasStoredSession: false),
        inkbunnyLoginUrl,
      );
      for (final path in [
        'lib/identity/widget/desktop_session.dart',
        'lib/identity/widget/session.dart',
      ]) {
        expect(
          File(path).readAsStringSync(),
          contains('inkbunnyCaptureInitialUrl'),
          reason: path,
        );
      }
    });
  });
}
