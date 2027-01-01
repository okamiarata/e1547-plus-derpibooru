import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1394 (Okami 2027-01-01 14:33 CST, PC): nhentai
/// «sigue sin mantener la sesion guardada» — Sign
/// in/Register nav on reopening sign-in. The §1040
/// proof accepted any non-transport cookie, so an
/// age_verified-only jar saved under the signed nav
/// and bannered as a saved session (MangaDex §1393
/// class). Only access_token/refresh_token count.
void main() {
  const String token = 'token-value-0123456789abcdef0123456789';
  const String signedPage =
      'Popular Now Favorites https://nhentai.net/favorites/ '
      'https://nhentai.net/users/okamiarata/ '
      'https://nhentai.net/logout/';

  test('§1394 age_verified-only page never lights Confirm', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'age_verified': '1', '_ga': 'y'},
        pageHtml: signedPage,
        pageUrl: 'https://nhentai.net/',
        host: 'nhentai.net',
      ),
      isFalse,
    );
    expect(nhentaiCookiesHaveToken(const {'age_verified': '1'}), isFalse);
    expect(nhentaiCookiesHaveToken(const {'access_token': token}), isTrue);
    expect(nhentaiCookiesHaveToken(const {'refresh_token': token}), isTrue);
  });

  test('§1394 token cookie + signed nav lights, guest vetoes', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'age_verified': '1', 'access_token': token},
        pageHtml: signedPage,
        pageUrl: 'https://nhentai.net/',
        host: 'nhentai.net',
      ),
      isTrue,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'access_token': token},
        pageHtml: 'Popular Now Sign in Register /favorites/',
        pageUrl: 'https://nhentai.net/',
        host: 'nhentai.net',
      ),
      isFalse,
    );
  });

  test('§1394 stored proof is token, jar still seeds, parent domain', () {
    final Identity ageOnly = Identity(
      id: 1,
      host: 'https://nhentai.net',
      username: 'okamiarata',
      headers: const {'Cookie': 'age_verified=1'},
    );
    expect(hasStoredWebsiteSession(ageOnly), isFalse);
    expect(storedWebsiteSessionCookies(ageOnly), isNotEmpty);

    final Identity withToken = Identity(
      id: 2,
      host: 'https://nhentai.net',
      username: 'okamiarata',
      headers: {'Cookie': 'age_verified=1; access_token=$token'},
    );
    expect(hasStoredWebsiteSession(withToken), isTrue);
    expect(nhentaiHeadersHaveToken(withToken.headers), isTrue);
    expect(
      captureSeedDomainForHost('https://nhentai.net', 'nhentai.net'),
      '.nhentai.net',
    );
    expect(
      captureSeedDomainForHost('https://example.com', 'example.com'),
      'example.com',
    );

    // Seed sites use the parent-domain helper.
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    final String cookie = File(
      'lib/account/widget/cookie.dart',
    ).readAsStringSync();
    expect(desktop, contains('captureSeedDomainForHost'));
    expect(cookie, contains('captureSeedDomainForHost'));
  });
}
