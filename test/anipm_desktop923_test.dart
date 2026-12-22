import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §923 (Okami 2026-12-22 11:01 CST, §922 desktop,
/// Tougen Anki ep. 1: «Anipm no solo no abre en
/// embeded, si no que abre la ventana completa en
/// ves de solo el reproductor»): the §919 hidden
/// fetch leg still named no embed on Okami's
/// desktop, so the §852 fallback launched the
/// episode page — and the §882 keep-page isolation
/// showed the whole SPA (nav, episode list,
/// «¿Seguir viendo?» overlay) instead of only the
/// player. The page itself mounts and plays there,
/// so resolution gains a hidden page-probe leg and
/// the desktop window isolates AniPM solo-player.
void main() {
  const String episode = 'https://anipm.pk/anime/tougen-anki?ep=1&lang=dub';

  test('§923 probe reads the settlar iframe the page framed', () {
    expect(aniPmEmbedProbeJs, contains('embed.settlar.io/embed/'));
    expect(aniPmEmbedProbeJs, contains("post('embed:' + embed)"));
    expect(aniPmEmbedProbeJs, contains("post('stream:' + stream)"));
    // The hidden probe never clicks Continuar:
    // starting playback unseen would break §902.
    expect(aniPmEmbedProbeJs, isNot(contains('continuar')));
    expect(aniPmEmbedProbeJs, isNot(contains('.click()')));
    expect(
      aniPmEmbedFromProbe('embed:https://embed.settlar.io/embed/v1?t=x'),
      'https://embed.settlar.io/embed/v1?t=x',
    );
    expect(aniPmEmbedFromProbe('embed:https://anipm.pk/anime/x?ep=1'), null);
    expect(aniPmEmbedFromProbe('error:none'), null);
    expect(
      aniPmStreamFromProbe('stream:https://media.settlar.io/hls/master.m3u8'),
      'https://media.settlar.io/hls/master.m3u8',
    );
    expect(aniPmStreamFromProbe('stream:blob:https://anipm.pk/x'), null);
    expect(
      aniPmStreamFromProbe('embed:https://embed.settlar.io/embed/v1'),
      null,
    );
  });

  test('§923 probe is the last resolution leg, cached', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains("leg = 'hidden-page-probe'"));
    expect(video, contains('script: aniPmEmbedProbeJs'));
    expect(video, contains('_aniPmProbedStreams[url] = probedStream'));
    // Integrated stage plays a probed stream even
    // with no embed, and over a streamless session.
    expect(video, contains('stream = _aniPmProbedStreams[url];'));
    expect(video, contains('resolved?.stream ?? _aniPmProbedStreams[url]'));
    // A probed embed caches like a resolved one, so
    // the fallback window launches only the player.
    expect(video, contains('_aniPmResolved[url] = embed'));
  });

  test('§923 desktop window isolates AniPM solo-player', () {
    final String solo = episodePlayerIsolationJs(
      episode,
      soloPlayerWindow: true,
    )!;
    // Generic isolation + Continuar click, never
    // Empezar (restart) and never the §882 page.
    expect(solo, contains('__fluffyIsolate'));
    expect(solo, contains('__fluffyAniPmResume'));
    expect(solo, contains(r'/^(continuar|continue)\b/i'));
    expect(solo, isNot(contains('empezar')));
    // Cross-origin iframe counts as started, so the
    // §921 timeout never restores the full page.
    expect(solo, contains('iframe[src*="settlar"]'));
    expect(solo, contains('(ok && !!iframePlayer)'));
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('soloPlayerWindow: true'));
  });

  test('§923 Anikoto deterministic getSources leg, reference shape', () {
    // Okami 2026-12-22 11:04 CST, §922 desktop
    // MegaPlay window: «anikoto tampoco esta
    // embeded, usa de referencia lo que hiciste con
    // hentaila, picarto y twitch que si salen
    // embeded» — plain sources resolve in Dart.
    expect(
      anikotoStreamFromSources({
        'sources': [
          {'file': 'https://megaplay.buzz/hls/master.m3u8?t=x'},
        ],
      }),
      'https://megaplay.buzz/hls/master.m3u8?t=x',
    );
    expect(
      anikotoStreamFromSources({'sources': 'https://cdn.example/v.mp4'}),
      'https://cdn.example/v.mp4',
    );
    // The enc-only answer names nothing in Dart.
    expect(anikotoStreamFromSources({'enc': 'abc', 'tracks': []}), null);
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains("leg = 'direct-getsources'"));
    expect(video, contains('anikotoStreamFromSources(sources)'));
    expect(video, contains("'AnikotoIntegrated probe leg'"));
  });

  test('§923 Anikoto probe: in-page sources, state scan, muted play', () {
    expect(anikotoStreamProbeJs, contains('getSourcesNew'));
    expect(anikotoStreamProbeJs, contains("post('stream-api:' + file)"));
    expect(anikotoStreamProbeJs, contains('documentElement.innerHTML'));
    expect(anikotoStreamProbeJs, contains('Object.keys(window)'));
    // Native play restored for the probe, muted.
    expect(
      anikotoStreamProbeJs,
      contains('delete HTMLMediaElement.prototype.play'),
    );
    expect(anikotoStreamProbeJs, contains('v.muted = true'));
    expect(anikotoStreamProbeJs, contains('startMuted()'));
    expect(
      anikotoStreamFromProbe(
        'stream-api:https://megaplay.buzz/hls/master.m3u8',
      ),
      'https://megaplay.buzz/hls/master.m3u8',
    );
  });

  test('§923 Bilibili reference: guest cookies ride embed legs', () {
    // Okami 2026-12-22 11:05 CST: «Tambien bilibili
    // sale embeded asi que igual se puede usar de
    // referencia» — its buvid guest cookies ride
    // every API leg (§896); AniPM/Anikoto legs
    // dropped page-set cookies between requests.
    expect(
      embedCookiePair('cf_clearance=abc; Path=/; HttpOnly'),
      'cf_clearance=abc',
    );
    expect(embedCookiePair('no-equals'), null);
    expect(embedCookiePair('=value'), null);
    final Map<String, Map<String, String>> jar = {
      'anipm.pk': {'a': '1'},
      'megaplay.buzz': {'b': '2'},
    };
    expect(embedCookieHeader(jar, 'anipm.pk'), 'a=1');
    expect(embedCookieHeader(jar, 'www.anipm.pk'), 'a=1');
    expect(embedCookieHeader(jar, 'example.com'), null);
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('_embedCookieJar'));
    expect(video, contains("leg = 'direct-primed'"));
    // Bilibili reference itself untouched.
    expect(video, contains('_fetchBilibiliJson'));
    expect(video, contains('_bilibiliBuvidCookie'));
  });

  test('§923 Hanime probe starts muted, scans page state', () {
    // Okami 2026-12-22 11:07 CST, §922 desktop
    // poster window: «Hanime sigue sin dejar
    // reproducir» — §921 fixed the grey window, but
    // the probe still depended on a poster tap
    // under §902-silenced play().
    expect(hanimeStreamProbeJs, contains('startMuted()'));
    expect(
      hanimeStreamProbeJs,
      contains('delete HTMLMediaElement.prototype.play'),
    );
    expect(hanimeStreamProbeJs, contains('v.muted = true'));
    expect(hanimeStreamProbeJs, contains('Object.keys(window)'));
    expect(hanimeStreamProbeJs, contains('clientX'));
    // Shared snippet, Anikoto probe included.
    expect(anikotoStreamProbeJs, contains('startMuted()'));
    expect(hiddenProbeMutedPlayJs, contains('const startMuted'));
    // Fallback window poster tap carries coordinates.
    final String isolate = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/x',
      soloPlayerWindow: true,
    )!;
    expect(isolate, contains('clientX: rect.left'));
  });

  test('§923 mobile AniPM keeps its page, sisters intact', () {
    final String mobile = episodePlayerIsolationJs(episode)!;
    expect(mobile, contains('__fluffyAniPm'));
    expect(mobile, isNot(contains('__fluffyIsolate')));
    expect(mobile, isNot(contains('__fluffyAniPmResume')));
    // Sister episode pages isolate as before, with
    // or without the desktop-window flag.
    const String hanime = 'https://hanime.tv/videos/hentai/x';
    expect(
      episodePlayerIsolationJs(hanime, soloPlayerWindow: true),
      episodePlayerIsolationJs(hanime),
    );
    expect(
      episodePlayerIsolationJs(hanime),
      isNot(contains('__fluffyAniPmResume')),
    );
  });
}
