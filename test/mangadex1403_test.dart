import 'dart:convert';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1403 (Okami 2027-01-01 15:28 CST, Android):
/// signed-in MangaDex home (avatar visible) but the
/// check stayed opaque — «Mangadex ya no me deja
/// confirmar sesion». §1393 judged the token through
/// the plausibility filter that drops the expired
/// ~15-minute access JWT (§789).
void main() {
  String jwt(int expSeconds) {
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    return '${part({'alg': 'none'})}.${part({'exp': expSeconds, 'sub': 'user-1'})}.signature-0123456789';
  }

  final String expired = jwt(1000000000);
  final String fresh = jwt(
    DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
  );

  test('§1403 expired access JWT on signed page lights Confirm', () {
    expect(mangaDexStorageHasToken({'auth._token.local': expired}), isTrue);
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        pageHtml:
            'Popular New Titles Latest Updates '
            'fluffyhoofs-hrefs: https://mangadex.org/titles',
        pageUrl: 'https://mangadex.org/',
        webStorage: {'auth._token.local': 'Bearer $expired'},
        host: 'https://mangadex.org',
      ),
      isTrue,
    );
  });

  test('§1403 guest prompt vetoes leftover token, cookie-only stays dark', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        pageHtml: 'Sign In Register Popular New Titles',
        pageUrl: 'https://mangadex.org/',
        webStorage: {'auth._token.local': expired},
        host: 'https://mangadex.org',
      ),
      isFalse,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'session': 'cookie-value-0123456789abcdef'},
        pageHtml: 'okamiarata Log out',
        pageUrl: 'https://mangadex.org/',
        host: 'https://mangadex.org',
      ),
      isFalse,
    );
    expect(mangaDexStorageHasToken({'auth._token.local': 'null'}), isFalse);
    expect(
      mangaDexStorageHasToken({'auth._refresh_token.local': fresh}),
      isTrue,
    );
  });

  test('§1403 confirm save keeps raw token entries', () {
    final String? encoded = encodeCustomHostWebStorageSession({
      'auth._token.local': expired,
      'theme': 'dark',
    });
    expect(encoded, isNotNull);
    final Map<String, dynamic> decoded =
        jsonDecode(encoded!) as Map<String, dynamic>;
    expect(decoded['auth._token.local'], expired);
    expect(decoded.containsKey('theme'), isFalse);
  });
}
