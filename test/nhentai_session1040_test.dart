import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1040 nhentai lights signed in, guest stays opaque', () {
    // Screenshot 2026-12-25 20:34 CST: signed-in home,
    // Popular Now loaded, check opaque; cookie name
    // outside the generic candidate gate (HAR §1014
    // sanitized), signed markers are Favorites/users.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'access_token': 'token-value-0123456789', '_ga': 'y'},
        pageHtml:
            'Popular Now Favorites https://nhentai.net/favorites/ '
            'https://nhentai.net/users/okamiarata/ '
            'https://nhentai.net/logout/',
        pageUrl: 'https://nhentai.net/',
        host: 'nhentai.net',
      ),
      isTrue,
    );
    // Users href alone also proves it.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'refresh_token': 'token-value-0123456789'},
        pageHtml: 'Popular Now https://nhentai.net/users/okamiarata/',
        pageUrl: 'https://nhentai.net/',
        host: 'nhentai.net',
      ),
      isTrue,
    );
    // Guest: Sign in/Register vetoes even a favorites
    // mention and a real-shaped cookie.
    expect(
      customHostCaptureSessionReady(
        cookies: const {
          'access_token': 'token-value-0123456789',
          'cf_clearance': 'z',
        },
        pageHtml: 'Popular Now Sign in Register /favorites/',
        pageUrl: 'https://nhentai.net/',
        host: 'nhentai.net',
      ),
      isFalse,
    );
    // Transport cookies only never light it.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'_ga': 'y', 'cf_clearance': 'z', 'csrftoken': 'w'},
        pageHtml: 'Popular Now https://nhentai.net/favorites/',
        pageUrl: 'https://nhentai.net/',
        host: 'nhentai.net',
      ),
      isFalse,
    );
    // Login form never lights, whatever the jar holds.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'refresh_token': 'token-value-0123456789'},
        pageHtml: 'Sign in <input type="password"> /favorites/',
        pageUrl: 'https://nhentai.net/login/',
        host: 'nhentai.net',
      ),
      isFalse,
    );
  });

  test('§1040 capture wired mobile + desktop, guest unchanged', () {
    final String cookie = File(
      'lib/account/widget/cookie.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    // Probe list + readiness branch + §1040 finished gate.
    expect('isNhentaiHost('.allMatches(cookie).length, greaterThanOrEqualTo(3));
    expect(
      'isNhentaiHost('.allMatches(desktop).length,
      greaterThanOrEqualTo(2),
    );
    expect(cookie, contains('SessionDetect leg'));
    expect(sourceGuestAllowed('https://nhentai.net'), isTrue);
    expect(sourceWebsiteSessionOnly('https://nhentai.net'), isTrue);
  });
}
