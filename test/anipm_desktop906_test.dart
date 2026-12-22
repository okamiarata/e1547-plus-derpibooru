import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §906 (Okami 2026-12-22 00:35 CST, §901 desktop:
/// «Se sigue reproduciendo por fuera y no embeded»,
/// settlar player window playing): bootstrap +
/// settlar/session answer the plain Dart client, but
/// embed.settlar.io embed-session answers it with a
/// Cloudflare 403 (verified live guest 2026-12-22),
/// while the real browser window passes — so the
/// integrated stage never resolved a stream and fell
/// back to the §852 window every time.
void main() {
  test('§906 settlar media headers are the HAR shape', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://media.settlar.io/v1/object/example',
    );
    expect(headers, isNotNull);
    // HAR media legs: Origin of the embed page, no
    // Referer, desktop agent, no-cache.
    expect(headers!['Origin'], 'https://embed.settlar.io');
    expect(headers.containsKey('Referer'), isFalse);
    expect(headers['User-Agent'], contains('X11; Linux x86_64'));
    expect(headers['Cache-Control'], 'no-cache');
    // Embed documents keep their Referer.
    expect(
      mediaHttpHeaders('https://embed.settlar.io/embed/v1?t=x')?['Referer'],
      'https://embed.settlar.io/',
    );
  });

  test('§906 embed-session answer parses to stream', () {
    final resolved = aniPmStreamFromEmbedSession({
      'source': 'https://media.settlar.io/v1/object/example',
      'subtitles': [
        {
          'url': 'https://media.settlar.io/v1/object/sub',
          'label': 'English CC',
          'default': true,
        },
      ],
    });
    expect(resolved?.stream, contains('media.settlar.io'));
    expect(resolved?.subtitle, contains('/sub'));
    // A Cloudflare challenge body is not a session.
    expect(aniPmStreamFromEmbedSession(null), isNull);
    expect(aniPmStreamFromEmbedSession({'error': 'x'}), isNull);
  });

  test('§906 desktop embed-session retries in hidden web session', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Shared leg: direct first, hidden web session
    // standing on the embed page on desktop.
    expect(video, contains('_fetchAniPmEmbedSession'));
    expect(video, contains('websiteJsonFetcher'));
    expect(video, contains('pageUrl: embed'));
    expect(video, contains('philomenaDesktopWebView'));
    // Both the integrated stage and the subtitle
    // probe use the shared leg (definition + 2 calls).
    expect('_fetchAniPmEmbedSession('.allMatches(video).length, 3);
    // Outcome logged by leg, never with URLs/tokens.
    expect(video, contains('AniPmIntegrated embed-session leg'));
    // Host-specific agent wins over the mobile one.
    expect(video, contains("!mediaHeaders.containsKey('User-Agent')"));
  });
}
