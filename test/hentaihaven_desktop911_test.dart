import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §911 (Okami 2026-12-22 00:49 CST, desktop §901):
/// «R34 en hentaihaven se reproduce asi, pero los
/// hentai se ven bien, aunque no estan embeded» —
/// capture: pre-roll ad video small in the corner
/// («Ad · 17s», «Skip in 3s»), title/metadata/About
/// panel all visible, no player stage. Causes: the
/// havenclick ad network was missing from the ad
/// hosts, «a real <video> wins» let the small ad
/// beat the big player iframe, the box climb entered
/// the article layout, a playing ad counted as
/// playback and ended the passes, and the integrated
/// episode-HTML fetch died on Cloudflare 403 before
/// ever seeing the page.
void main() {
  const String r34 =
      'https://hentaihaven.xxx/rule34/video/'
      'medicham-blowjob-orange-peel/';
  const String watch = 'https://hentaihaven.xxx/watch/slug/episode-1/';

  test('§911 havenclick is an ad host everywhere', () {
    expect(isEmbeddedAdHost('cdn.havenclick.com'), isTrue);
    expect(isEmbeddedAdHost('js.havenclick.com'), isTrue);
    expect(isEmbeddedAdHost('t.havenclick.com'), isTrue);
    expect(isEmbeddedAdHost('hentaihaven.xxx'), isFalse);
    final String js = episodePlayerIsolationJs(r34)!;
    expect(js, contains("'havenclick.com'"));
    // Ad source may live in currentSrc/<source>/poster.
    expect(js, contains('el.currentSrc'));
    expect(js, contains("querySelector('source[src]')"));
  });

  test('§911 largest stage wins, ad never counts as playing', () {
    final String js = episodePlayerIsolationJs(r34)!;
    expect(js, contains('candArea(b) - candArea(a)'));
    expect(js, contains('candArea(player) * 0.6'));
    expect(js, isNot(contains('A real <video> wins')));
    // anyPlaying + watchdog + nudge all skip ad videos.
    expect('!isAd(v)'.allMatches(js).length, greaterThanOrEqualTo(4));
  });

  test('§911 box never climbs into page chrome', () {
    final String js = episodePlayerIsolationJs(r34)!;
    expect(js, contains('playerArea * 3'));
    expect(js, contains("p.querySelector('h1, h2')"));
    expect(js, contains('!box.contains(heading)'));
  });

  test('§911 integrated leg retries via hidden web session', () {
    // §918: Haven routes its own probe leg now; the
    // §911 episodeHtml hidden-session leg stays for
    // the other episode sources.
    expect(desktopIntegratedKind(r34), DesktopIntegratedKind.hentaiHaven);
    expect(desktopIntegratedKind(watch), DesktopIntegratedKind.hentaiHaven);
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final int leg = video.indexOf('EpisodeHtmlIntegrated leg');
    expect(leg, greaterThanOrEqualTo(0));
    expect(video, contains("leg = 'hidden-web-session'"));
    expect(video, contains('pageUrl: url'));
    // Honest fallback stays: no stream named, no fake.
    expect(
      embeddedStreamFromHtml(
        '<iframe src="https://hentaihaven.xxx/player.php?t=x">'
        '</iframe>',
      ),
      isNull,
    );
  });

  test('§911 ad stream never wins over the real stream', () {
    const String html =
        '{"file":"https://cdn.havenclick.com/ads/preroll.mp4",'
        '"sources":[{"file":"https://cdn.example.net/v/master.m3u8"}]}';
    expect(
      embeddedStreamFromHtml(html),
      'https://cdn.example.net/v/master.m3u8',
    );
    expect(
      embeddedStreamFromHtml(
        '{"file":"https://cdn.havenclick.com/ads/preroll.mp4"}',
      ),
      isNull,
    );
  });

  test('§911 siblings share it, AniPM untouched', () {
    for (final String url in [
      'https://hanime.tv/videos/hentai/slug-1',
      'https://hentaila.com/media/slug/1',
      watch,
      'https://anikoto.cz/watch/slug/ep-1',
      'https://animeonsen.xyz/watch/slug',
    ]) {
      final String js = episodePlayerIsolationJs(url)!;
      expect(js, contains('candArea'), reason: url);
      expect(js, contains('havenclick.com'), reason: url);
    }
    final String anipm = episodePlayerIsolationJs(
      'https://anipm.pk/anime/slug?ep=1',
    )!;
    expect(anipm, isNot(contains('candArea')));
  });
}
