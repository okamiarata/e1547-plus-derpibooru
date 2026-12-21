import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §845 (Okami 2026-12-21 12:15/12:17 CST): ToonKotsu
// Google sign-in on desktop stuck blank on Google's
// «Redirigiendo» page; on retry Google let him in but
// Confirm never lit.
void main() {
  bool allowed(String url) =>
      captureHostNavigationAllowed('https://toonkotsu.com', Uri.parse(url));

  test('§845 Google SetSID chain passes the capture guard', () {
    // The sign-in start and callback are same-origin
    // (/api/account/google?back=… per the site chunk).
    expect(
      allowed('https://toonkotsu.com/api/account/google?back=%2F'),
      isTrue,
    );
    expect(
      allowed('https://accounts.google.com/o/oauth2/v2/auth?client_id=x'),
      isTrue,
    );
    // Cookie-setting hops WebKitGTK decides as
    // navigations (Android never sees server redirects):
    // blocking these left the redirect page blank.
    expect(
      allowed(
        'https://accounts.youtube.com/accounts/SetSID'
        '?ssdc=1&sidt=x&continue=https://accounts.google.com/',
      ),
      isTrue,
    );
    expect(allowed('https://accounts.google.com.mx/signin/oauth'), isTrue);
    expect(allowed('https://accounts.google.co.jp/'), isTrue);
    expect(
      allowed('https://www.google.com/accounts/SetSID?continue=x'),
      isTrue,
    );
    expect(allowed('https://login.microsoft.com/'), isTrue);
    // Ads/popups still refused (§703 intact).
    expect(allowed('https://www.aliexpress.com/item/1'), isFalse);
    expect(allowed('https://ads.example.net/pop'), isFalse);
    expect(allowed('https://www.youtube.com/watch?v=x'), isFalse);
  });

  test('§845 external auth host detection spares the source itself', () {
    expect(
      captureExternalAuthHost(
        'https://toonkotsu.com',
        Uri.parse('https://accounts.google.com/signin/oauth/consent'),
      ),
      isTrue,
    );
    expect(
      captureExternalAuthHost(
        'https://toonkotsu.com',
        Uri.parse('https://accounts.youtube.com/accounts/SetSID'),
      ),
      isTrue,
    );
    expect(
      captureExternalAuthHost(
        'https://toonkotsu.com',
        Uri.parse('https://toonkotsu.com/'),
      ),
      isFalse,
    );
    // Twitch capturing itself is not external auth.
    expect(
      captureExternalAuthHost(
        'https://twitch.tv',
        Uri.parse('https://www.twitch.tv/login'),
      ),
      isFalse,
    );
    // YouTube capture starts on Google: that page is its
    // own sign-in page, not a round-trip to skip.
    expect(
      captureExternalAuthHost(
        'https://accounts.google.com/ServiceLogin?service=youtube',
        Uri.parse('https://accounts.google.com/ServiceLogin'),
      ),
      isFalse,
    );
  });

  test('§845 ToonKotsu return from Google lights Confirm', () {
    // Returned signed-in, SPA account/profile marker not
    // settled yet, callback minted the tk-* cookie.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'tk-session': 'abc'},
        pageHtml:
            'Latest Continue reading Sign in or create an account '
            'data-profile-button="out"',
        pageUrl: 'https://toonkotsu.com/',
        host: 'https://toonkotsu.com',
        returnedFromExternalAuth: true,
      ),
      isTrue,
    );
    // Guest never made the round-trip: same page/cookie
    // stays opaque (§728 intact).
    expect(
      customHostCaptureSessionReady(
        cookies: const {'tk-session': 'abc'},
        pageHtml:
            'Latest Sign in or create an account '
            'data-profile-button="out"',
        pageUrl: 'https://toonkotsu.com/',
        host: 'https://toonkotsu.com',
      ),
      isFalse,
    );
    // Still on Google: no return yet, never lights.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'tk-session': 'abc'},
        pageHtml: 'Redirigiendo',
        pageUrl: 'https://accounts.google.com/o/oauth2/v2/auth',
        host: 'https://toonkotsu.com',
        returnedFromExternalAuth: true,
      ),
      isFalse,
    );
    // Settled markers still light without the round-trip
    // (§736/§787 unchanged).
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        pageHtml: 'data-profile-button="in" your profile and account',
        pageUrl: 'https://toonkotsu.com/',
        host: 'https://toonkotsu.com',
      ),
      isTrue,
    );
  });

  test('§845 desktop captures pass the round-trip proof', () {
    final String gallery = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    expect(gallery, contains('returnedFromExternalAuth: _sawExternalAuth'));
    expect(gallery, contains('captureExternalAuthHost('));
    expect(gallery, contains('_refreshing'));
    final String streaming = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(streaming, contains('returnedFromExternalAuth: _sawExternalAuth'));
    expect(streaming, contains('captureExternalAuthHost('));
  });
}
