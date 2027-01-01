import 'dart:convert';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1393 (Okami 2027-01-01 14:27 CST, PC): MangaDex
/// Status saved locally «Sign in to sync» although a
/// session was saved — a cookie-only capture lit
/// Confirm and saved a jar with no auth token.
void main() {
  const String token = 'token-value-0123456789abcdef0123456789';

  test('§1393 cookie-only page never lights Confirm', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'session': 'cookie-value-0123456789abcdef'},
        pageHtml: 'okamiarata Log out /settings /notifications',
        pageUrl: 'https://mangadex.org/',
        expectedUsername: 'okamiarata',
        host: 'https://mangadex.org',
      ),
      isFalse,
    );
  });

  test('§1393 auth token in storage lights Confirm', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        pageHtml: 'okamiarata',
        pageUrl: 'https://mangadex.org/',
        webStorage: const {'auth._token.local': token},
        host: 'https://mangadex.org',
      ),
      isTrue,
    );
    expect(
      mangaDexStorageHasToken(const {'auth._refresh_token.local': token}),
      isTrue,
    );
    expect(mangaDexStorageHasToken(const {'theme': token}), isFalse);
  });

  test('§1393 stored proof is token, jar still seeds reconnect', () {
    final Identity cookieOnly = Identity(
      id: 1,
      host: 'https://mangadex.org',
      username: 'okamiarata',
      headers: const {'Cookie': 'session=cookie-value-0123456789abcdef'},
    );
    expect(hasStoredWebsiteSession(cookieOnly), isFalse);
    expect(storedWebsiteSessionCookies(cookieOnly), isNotEmpty);

    final Identity withToken = Identity(
      id: 2,
      host: 'https://mangadex.org',
      username: 'okamiarata',
      headers: {
        customHostWebStorageSessionHeader: jsonEncode({
          'auth._refresh_token.local': token,
        }),
      },
    );
    expect(hasStoredWebsiteSession(withToken), isTrue);
    expect(mangaDexHeadersHaveToken(withToken.headers), isTrue);
  });
}
