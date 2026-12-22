import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

/// §902 (Okami 2026-12-21 23:58 CST, desktop video +
/// Linux media controls «TikTok - Make Your Day»:
/// «Mira, tiktok reproduce audio sin que nada este
/// abierto»): TikTok was never recognised as an
/// embed, so its watch page was handed to mpv as a
/// web stream and kept sounding on Home with the bar
/// paused/frozen. A TikTok video is its official
/// player/v1 embed on every surface; a live is embed
/// HTML too; replacing/clearing a native bar session
/// pauses the player it leaves.
void main() {
  test('§902 TikTok video/live are embeds, pages are not', () {
    const String watch = 'https://www.tiktok.com/@elkennys3500/video/123456';
    expect(isEmbedPlayerUrl(watch), isTrue);
    expect(
      tiktokOfficialEmbedUrl(watch),
      'https://www.tiktok.com/player/v1/123456',
    );
    expect(
      embeddedPlayerUrlFor(watch),
      'https://www.tiktok.com/player/v1/123456',
    );
    expect(isEmbedPlayerUrl('https://www.tiktok.com/player/v1/123456'), isTrue);
    expect(
      tiktokOfficialEmbedUrl('https://www.tiktok.com/player/v1/123456'),
      'https://www.tiktok.com/player/v1/123456',
    );
    expect(isEmbedPlayerUrl('https://www.tiktok.com/@someone/live'), isTrue);
    expect(tiktokLivePageUrl('https://www.tiktok.com/@someone/live'), isTrue);
    // Home/profile/search are not players.
    expect(isEmbedPlayerUrl('https://www.tiktok.com/foryou'), isFalse);
    expect(isEmbedPlayerUrl('https://www.tiktok.com/@someone'), isFalse);
    expect(isEmbedPlayerUrl('https://www.tiktok.com/search?q=x'), isFalse);
    // Direct media stays native even on a TikTok CDN host.
    expect(
      isEmbedPlayerUrl('https://v16-webapp-prime.tiktok.com/video.mp4'),
      isFalse,
    );
    // Desktop: no honest integrated stream — §852
    // player window only, like YouTube (§895).
    expect(desktopIntegratedKind(watch), isNull);
    // Mobile: official iframe embed.
    expect(embeddedPlayerNeedsIframeWrapper(watch), isTrue);
  });

  test('§902 desktop window stays on the TikTok player', () {
    const String launch = 'https://www.tiktok.com/player/v1/123456';
    expect(
      desktopEmbedNavigationAllowed(
        pageUrl: launch,
        launchUrl: launch,
        requestUrl: launch,
      ),
      isTrue,
    );
    // Click-through to the watch page is refused.
    expect(
      desktopEmbedNavigationAllowed(
        pageUrl: launch,
        launchUrl: launch,
        requestUrl: 'https://www.tiktok.com/@elkennys3500/video/123456',
      ),
      isFalse,
    );
  });

  test('§902 wiring: card resolves embed, session pauses native', () {
    final String sources = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(sources, contains('tiktokOfficialEmbedUrl(entry.url)'));
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    // start() replacing a native item and clear()
    // both pause the leased player in the shared
    // session, not only in the bar X handler.
    expect(
      'unawaited(previous.pause())'.allMatches(playlist).length +
          'unawaited(held.pause())'.allMatches(playlist).length,
      greaterThanOrEqualTo(2),
    );
    expect(playlist, contains('§902: replacing a native session'));
    expect(playlist, contains('§902: clearing a native session'));
  });

  test('§902 hidden web session is silenced on both executors', () {
    // Okami hypothesis 2026-12-22 00:00 CST: «Creo que
    // es la websesion de fondo» — the hidden session
    // stands on TikTok /foryou for its API XHR and the
    // page autoplays with sound in the idle window.
    expect(hiddenWebSessionSilenceJs, contains('v.muted = true'));
    expect(hiddenWebSessionSilenceJs, contains('v.pause()'));
    expect(
      hiddenWebSessionSilenceJs,
      contains('HTMLMediaElement.prototype.play'),
    );
    for (final String path in const [
      'lib/post/data/philomena_desktop.dart',
      'lib/post/data/philomena_web.dart',
    ]) {
      final String code = File(path).readAsStringSync();
      expect(code, contains('hiddenWebSessionSilenceJs'), reason: path);
    }
  });
}
