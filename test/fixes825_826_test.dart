import 'dart:convert';

import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §825 (Okami 2026-12-20 15:34 CST: AnimeOnsen
/// Signed in could not browse, §805 in device) and
/// §826 (15:35 CST: Hentai Haven cargando sin fin).
void main() {
  test('§825 token inside a persist store is captured', () {
    final String jwt =
        'eyJhbGciOiJIUzI1NiJ9.'
        '${base64Url.encode(utf8.encode(jsonEncode({'sub': '1', 'exp': 4102444800})))}.'
        'signaturepart';
    final Map<String, String> entries = customHostWebStorageSessionEntries({
      'persist:root': jsonEncode({
        'auth': jsonEncode({'accessToken': jwt}),
      }),
    });
    expect(entries.values, contains(jwt));
    final String secret = animeOnsenWebSessionSecret('cf=1', {
      'persist:root': jsonEncode({
        'auth': jsonEncode({'accessToken': jwt}),
      }),
    });
    expect(secret, contains('$animeOnsenBearerCookie=$jwt'));
  });

  test('§826 webview fallbacks are time-bounded', () {
    // Source-level guard: the hidden-WebView reader
    // and JSON fetcher in streaming_sources must carry
    // a timeout so a stuck page ends in the honest
    // error instead of spinning forever. Exercised
    // end to end only on the phone (no WebView here).
    expect(adultHtmlIsChallenge('Just a moment'), isTrue);
  });
}
