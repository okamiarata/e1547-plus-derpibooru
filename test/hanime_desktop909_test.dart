import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §909 (Okami 2026-12-22 00:43 CST, desktop §901):
/// «Hanime sigue trabado al abrir video en
/// escritorio» — HTVPlayer poster fullscreen with
/// its play circle, nothing starting. The §897
/// poster click was one-shot: a click landing
/// before HTVPlayer hydrated was lost, the flag
/// blocked retries, and the timer counted the
/// click as «started» and stopped after ~5s.
void main() {
  const String hanime =
      'https://hanime.tv/videos/hentai/'
      'ochiru-part-tsuma-toshishita-otoko-to-no-jouji-'
      'ni-oboreta-hate-ni-1';

  test('§909 poster click retries while stuck', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    // Throttled re-click, capped, never one-shot.
    expect(js, contains('__fluffyPosterClickAt'));
    expect(js, contains('__fluffyPosterClicks'));
    expect(js, contains('1800'));
    expect(js, contains('posterVisible(posterBtn)'));
    expect(js, isNot(contains('!window.__fluffyPosterClicked')));
    // Poster click still precedes any v.play().
    expect(
      js.indexOf('clickPoster(posterBtn)'),
      lessThan(js.indexOf('v.play().catch')),
    );
  });

  test('§909 a click alone never ends the passes', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    // Only real playback, or the poster gone after a
    // click, counts as started.
    expect(js, contains('anyPlaying(document)'));
    expect(js, contains('!posterVisible(posterNow)'));
    expect(js, isNot(contains('var started = window.__fluffyPosterClicked')));
  });

  test('§909 poster clicks before any video mounts', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    // No-candidate branch clicks a document-level
    // poster instead of returning silently.
    final int noCand = js.indexOf('if (!cands.length)');
    final int early = js.indexOf('posterIn(document)');
    expect(noCand, greaterThanOrEqualTo(0));
    expect(early, greaterThan(noCand));
    expect(js, contains('clickPoster(earlyPoster)'));
  });

  test('§909 sourced paused video fallback + watchdog', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    // After repeated poster clicks, a sourced paused
    // video under the thumbnail plays and the §897
    // watchdog hides the poster once frames move.
    expect(js, contains('__fluffyPosterClicks || 0) >= 3'));
    expect(js, contains('v.currentSrc || v.src'));
    expect(js, contains("poster.style.display = 'none'"));
  });

  test('§909 siblings share it, AniPM untouched', () {
    for (final String url in [
      'https://hentaila.com/media/slug/1',
      'https://hentaihaven.xxx/watch/slug/',
      'https://anikoto.cz/watch/slug/ep-1',
      'https://animeonsen.xyz/watch/slug',
    ]) {
      final String js = episodePlayerIsolationJs(url)!;
      expect(js, contains('clickPoster'), reason: url);
    }
    final String anipm = episodePlayerIsolationJs(
      'https://anipm.pk/anime/slug?ep=1',
    )!;
    expect(anipm, isNot(contains('clickPoster')));
  });
}
