import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §918 (Okami 2026-12-22 02:07 CST, §914 desktop:
/// «Hentai haven ya reproduce bien todo, solo falta
/// que este embeded» — R34 playing in the §852
/// window behind its «Anuncio» modal + Reanudar):
/// §911 fixed the window, but the episodeHtml leg
/// only reads the stream the page HTML names and
/// Haven's player (iframe player.php + obfuscated
/// token, §897) names none, so everything still
/// fell outside. Same §915/§917 transport: hidden
/// web session probe reads the playlist its own
/// player requested, second leg on the player
/// iframe when cross-origin.
void main() {
  const String watch = 'https://hentaihaven.xxx/watch/example/';
  const String r34 = 'https://hentaihaven.xxx/rule34/video/example/';

  test('§918 Haven watch/R34 route integrated, pages do not', () {
    expect(desktopIntegratedKind(watch), DesktopIntegratedKind.hentaiHaven);
    expect(desktopIntegratedKind(r34), DesktopIntegratedKind.hentaiHaven);
    expect(desktopIntegratedKind('https://hentaihaven.xxx/'), isNull);
    expect(desktopIntegratedKind('https://hentaihaven.xxx/rule34/'), isNull);
    // Sisters keep their routes.
    expect(
      desktopIntegratedKind('https://hanime.tv/videos/hentai/example-1'),
      DesktopIntegratedKind.hanime,
    );
    expect(
      desktopIntegratedKind('https://hentaila.com/media/example/1'),
      DesktopIntegratedKind.episodeHtml,
    );
  });

  test('§918 probe dismisses ad, reads playlist, names iframe', () {
    expect(hentaiHavenStreamProbeJs, contains('reanudar'));
    expect(hentaiHavenStreamProbeJs, contains('havenclick.com'));
    expect(hentaiHavenStreamProbeJs, contains('getEntriesByType'));
    expect(hentaiHavenStreamProbeJs, contains("post('stream:'"));
    expect(hentaiHavenStreamProbeJs, contains("post('iframe:'"));
    // Only https HLS/mp4, never an ad host.
    expect(
      hentaiHavenStreamFromProbe(
        'stream:https://cdn.hentaihaven.xxx/v/master.m3u8?t=x',
      ),
      'https://cdn.hentaihaven.xxx/v/master.m3u8?t=x',
    );
    expect(
      hentaiHavenStreamFromProbe('stream:https://cdn.example/v/ep.mp4'),
      'https://cdn.example/v/ep.mp4',
    );
    expect(
      hentaiHavenStreamFromProbe('stream:https://cdn.havenclick.com/ad.m3u8'),
      isNull,
    );
    expect(hentaiHavenStreamFromProbe('error:none'), isNull);
    expect(
      hentaiHavenStreamFromProbe('stream:blob:https://hentaihaven.xxx/1'),
      isNull,
    );
    expect(hentaiHavenStreamFromProbe('stream:$watch'), isNull);
    // Iframe leg: https non-ad, never the page itself.
    expect(
      hentaiHavenIframeFromProbe(
        'iframe:https://hentaihaven.xxx/player.php?id=1',
        watch,
      ),
      'https://hentaihaven.xxx/player.php?id=1',
    );
    expect(
      hentaiHavenIframeFromProbe('iframe:https://ads.havenclick.com/x', watch),
      isNull,
    );
    expect(hentaiHavenIframeFromProbe('iframe:$watch', watch), isNull);
    expect(hentaiHavenIframeFromProbe('error:none', watch), isNull);
  });

  test('§918 integrated wiring + window fallback stays', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('DesktopIntegratedKind.hentaiHaven'));
    expect(video, contains('hentaiHavenStreamProbeJs'));
    expect(video, contains('hentaiHavenIframeFromProbe'));
    expect(video, contains('HentaiHavenIntegrated probe leg'));
  });

  test('§918 Haven media carries site Referer + desktop agent', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://cdn.hentaihaven.xxx/videos/master.m3u8?t=x',
    );
    expect(headers?['Referer'], 'https://hentaihaven.xxx/');
    expect(headers?['User-Agent'], contains('X11; Linux'));
    expect(headers?['User-Agent'], isNot(contains('Mobile')));
  });
}
