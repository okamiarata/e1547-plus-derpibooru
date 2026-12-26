import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1037 both MyGallery light signed in, guest stays opaque', () {
    for (final String host in ['myhentaigallery.com', 'mymangagallery.com']) {
      // Cookie name outside the generic candidate gate,
      // signed-only hrefs in the avatar menu probe.
      expect(
        customHostCaptureSessionReady(
          cookies: const {'mhg_pref': 'x', '_ga': 'y'},
          pageHtml:
              'My Manga Gallery Sort by Newest '
              'https://$host/profile https://$host/logout',
          pageUrl: 'https://$host/',
          host: host,
        ),
        isTrue,
        reason: host,
      );
      // Guest: Log in / Sign up prompt, transport only.
      expect(
        customHostCaptureSessionReady(
          cookies: const {'_ga': 'y', 'cf_clearance': 'z'},
          pageHtml: 'My Manga Gallery Log in Sign up Sort by Newest',
          pageUrl: 'https://$host/',
          host: host,
        ),
        isFalse,
        reason: host,
      );
      // Login form never lights, whatever the jar holds.
      expect(
        customHostCaptureSessionReady(
          cookies: const {'mhg_pref': 'x'},
          pageHtml: 'Log in <input type="password"> /logout',
          pageUrl: 'https://$host/login',
          host: host,
        ),
        isFalse,
        reason: host,
      );
    }
  });

  test('§1037 capture lists wired mobile + desktop, sisters too', () {
    final String cookie = File(
      'lib/account/widget/cookie.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    for (final String hostFn in [
      'isMyGalleryHost',
      'isNhentaiHost',
      'isTmoHentaiHost',
      'isComixHost',
      'isBatCaveHost',
    ]) {
      // Probe list + readiness branch, both platforms.
      expect('$hostFn('.allMatches(cookie).length, greaterThanOrEqualTo(2));
      expect('$hostFn('.allMatches(desktop).length, greaterThanOrEqualTo(2));
    }
    expect(cookie, contains('SessionDetect leg'));
    // HentaiDB is guest-only: no session proof invented.
    expect(cookie, isNot(contains('isHentaiDbHost(_targetHost)')));
    // §1042: VerComicsPorno/VerMangaPorno too — the
    // sites really have no sign-in (Okami 2026-12-25).
    expect(cookie, isNot(contains('isVerComicsPornoHost(')));
    expect(cookie, isNot(contains('isVerMangaPornoHost(')));
    expect(desktop, isNot(contains('isVerComicsPornoHost(')));
    expect(desktop, isNot(contains('isVerMangaPornoHost(')));
  });

  test('§1037 guest browsing and manual save unchanged', () {
    for (final String host in [
      'https://myhentaigallery.com',
      'https://mymangagallery.com',
    ]) {
      expect(sourceGuestAllowed(host), isTrue);
      expect(sourceWebsiteSessionOnly(host), isTrue);
    }
  });
}
