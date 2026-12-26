import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1039 Comix lights signed in, guest stays opaque', () {
    // Screenshot 2026-12-25 20:32 CST: avatar + bell +
    // Reading History, cookie name outside the generic
    // candidate gate (HAR §1010 sanitized).
    expect(
      customHostCaptureSessionReady(
        cookies: const {'comix_pref': 'x', '_ga': 'y'},
        pageHtml:
            'COMIX ANNOUNCEMENTS Reading History Black Clover '
            'Notifications https://comix.ws/title/rrleg-black-clover',
        pageUrl: 'https://comix.ws/',
        host: 'comix.ws',
      ),
      isTrue,
    );
    // Logout / user href alone also proves it.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'comix_pref': 'x'},
        pageHtml: 'COMIX https://comix.ws/user Log out',
        pageUrl: 'https://comix.ws/user',
        host: 'comix.ws',
      ),
      isTrue,
    );
    // Guest: Sign in prompt vetoes even Reading History
    // text and a real-shaped cookie.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'comix_pref': 'x', 'cf_clearance': 'z'},
        pageHtml: 'COMIX Sign in Sign up Reading History',
        pageUrl: 'https://comix.ws/',
        host: 'comix.ws',
      ),
      isFalse,
    );
    // Transport cookies only never light it.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'_ga': 'y', 'cf_clearance': 'z'},
        pageHtml: 'COMIX Reading History Notifications',
        pageUrl: 'https://comix.ws/',
        host: 'comix.ws',
      ),
      isFalse,
    );
    // Login form never lights, whatever the jar holds.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'comix_pref': 'x'},
        pageHtml: 'Sign in <input type="password"> Reading History',
        pageUrl: 'https://comix.ws/login',
        host: 'comix.ws',
      ),
      isFalse,
    );
  });

  test('§1039 capture wired mobile + desktop, guest unchanged', () {
    final String cookie = File(
      'lib/account/widget/cookie.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    // Probe list + readiness branch + §1039 finished gate.
    expect('isComixHost('.allMatches(cookie).length, greaterThanOrEqualTo(3));
    expect('isComixHost('.allMatches(desktop).length, greaterThanOrEqualTo(2));
    expect(cookie, contains('SessionDetect leg'));
    expect(sourceGuestAllowed('https://comix.ws'), isTrue);
    expect(sourceWebsiteSessionOnly('https://comix.ws'), isTrue);
  });
}
