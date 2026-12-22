import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §897 (Okami 2026-12-21 21:02 CST, desktop §895):
/// Hanime opened with the video thumbnail fullscreen,
/// not playing visibly, while its audio sounded in
/// the background. The HTVPlayer poster button is the
/// only surface that dismisses the thumbnail; the
/// §784 isolation nudge played the bare <video>
/// behind it.
void main() {
  const String hanime =
      'https://hanime.tv/videos/hentai/muramata-san-no-aijou-3';

  test('§897 Hanime isolation clicks its poster first', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    // Poster surface named exactly as HTVPlayer ships
    // it (aria-label + poster img alt).
    expect(js, contains('button[aria-label="Play video" i]'));
    expect(js, contains('img[alt="Video poster" i]'));
    expect(js, contains('__fluffyPosterClicked'));
    // Poster click precedes any bare v.play() nudge
    // (§909: the click goes through clickPoster,
    // throttled and retried while the poster is up).
    expect(
      js.indexOf('clickPoster(posterBtn)'),
      lessThan(js.indexOf('v.play().catch')),
    );
    // Watchdog: playing under a poster hides it.
    expect(js, contains("poster.style.display = 'none'"));
    expect(js, contains('!v.paused && v.currentTime > 0'));
  });

  test('§897 siblings share the poster-safe nudge', () {
    for (final String url in [
      'https://hentaila.com/media/slug/1',
      'https://hentaihaven.xxx/watch/slug/',
      'https://anikoto.cz/watch/slug/ep-1',
      'https://animeonsen.xyz/watch/slug',
    ]) {
      final String js = episodePlayerIsolationJs(url)!;
      expect(js, contains('__fluffyPosterClicked'), reason: url);
      expect(js, contains('posterButton()'), reason: url);
    }
    // AniPM keeps its own page (§882), untouched.
    final String anipm = episodePlayerIsolationJs(
      'https://anipm.pk/anime/slug?ep=1',
    )!;
    expect(anipm, isNot(contains('__fluffyPosterClicked')));
  });

  test('§897 Hanime has no page-named direct stream', () {
    // Verified live guest 2026-12-21: the episode
    // page names no m3u8/mp4 (handshake-gated HLS),
    // so the integrated stage honestly falls back
    // to the §852 window instead of a black stage.
    expect(
      embeddedStreamFromHtml(
        '<div id="HTVPlayerContainer">'
        '<img alt="Video poster" src="https://hanime-cdn.com/p.webp">'
        '</div>',
      ),
      isNull,
    );
    expect(desktopIntegratedKind(hanime), isNotNull);
  });

  test('§897 HentaiLa dotanborito iframe resolves its HLS', () {
    // Okami 2026-12-21 21:07 CST: blank server-picker
    // window, one server loading mobile-sized. The
    // page's default iframe hash is its HLS name.
    expect(
      embeddedStreamFromHtml(
        '<iframe class="aspect-video" '
        'src="https://cdn.dotanborito.net/play/'
        'be82a5cb1d6df72671e9e42c210e42df" '
        'title="Episodio Embebido"></iframe>'
        '<iframe src="https://a.adtng.com/get/1"></iframe>',
      ),
      'https://cdn.dotanborito.net/m3u8/'
      'be82a5cb1d6df72671e9e42c210e42df',
    );
    // A short/non-hex id is not a player hash.
    expect(
      embeddedStreamFromHtml(
        '<iframe src="https://cdn.dotanborito.net/play/abc"></iframe>',
      ),
      isNull,
    );
  });

  test('§897 Hentai Haven desktop confirm lights signed in', () {
    bool ready(String html, Map<String, String> cookies) =>
        customHostCaptureSessionReady(
          cookies: cookies,
          pageHtml: html,
          pageUrl: 'https://hentaihaven.xxx/',
          host: 'hentaihaven.xxx',
        );
    // Okami 2026-12-21 21:09 CST capture: ACCOUNT /
    // username / Sign out in the sidebar.
    expect(
      ready(
        '<aside>ACCOUNT okamiarata Sign out My List '
        'Favourites Settings</aside>',
        {'hh_session': 'x', 'cf_clearance': 'y'},
      ),
      isTrue,
    );
    // Guest never lights (§728): sign-in prompt, and
    // transport-only cookies prove nothing.
    expect(
      ready('<aside>Sign in Register My List</aside>', {'hh_session': 'x'}),
      isFalse,
    );
    expect(ready('<aside>Sign out</aside>', {'cf_clearance': 'y'}), isFalse);
    expect(
      ready('<form><input type="password"></form>Sign out', {
        'hh_session': 'x',
      }),
      isFalse,
    );
  });
}
