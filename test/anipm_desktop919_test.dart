import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §919 (Okami 2026-12-22 09:51 CST, §918 desktop:
/// «Algo paso, ya no se reproduce anipm en escritorio
/// otra vez, y sigue sin estar embeded», black
/// anipm.pk window): the window title proves the
/// settlar embed resolution returned null on both
/// the integrated stage and the §852 fallback, so
/// the fallback launched the SPA episode page that
/// never mounts in WebKitGTK. Bootstrap/session
/// still answer 200 guest live from the VM, so the
/// plain Dart legs are what Okami's desktop refuses
/// or times out — with no second route, and stage +
/// subtitle probe racing duplicate pairs.
void main() {
  test('§919 embed resolution shares one in-flight leg', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('_aniPmEmbedInFlight'));
    expect(video, contains('_resolvedAniPmEmbedUrlOnce'));
    // Cached success still short-circuits; failure is
    // never cached, so the next surface retries.
    expect(video, contains('_aniPmResolved[url] = embed'));
  });

  test('§919 failed Dart legs retry in hidden session', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Bootstrap and session both re-asked from the
    // episode page itself, bounded, leg logged.
    expect(video, contains("leg = 'hidden-web-session'"));
    expect(video, contains('pageUrl: url,\n              url: bootstrapUrl'));
    expect(video, contains('pageUrl: url,\n                  url: sessionUrl'));
    expect(video, contains("'AniPmIntegrated embed leg'"));
    // §923 superseded the outcome expression: the
    // page-probe stream is its own logged outcome.
    expect(video, contains("'outcome': embed != null"));
    expect(video, contains("? 'stream'"));
  });

  test('§919 hidden answers parse through the same helpers', () {
    const String url = 'https://anipm.pk/anime/beastars-1544?ep=1';
    expect(desktopIntegratedKind(url), DesktopIntegratedKind.anipm);
    final String? bootstrapUrl = aniPmPlaybackBootstrapUrl(url);
    expect(
      bootstrapUrl,
      'https://anipm.pk/api/anime/playback-bootstrap'
      '/settlar/beastars-1544?ep=1&lang=sub&core=0',
    );
    final String? sessionUrl = aniPmSettlarSessionUrl(url, {
      'settlarSelection': 'sel',
      'effectiveLanguage': 'sub',
    });
    expect(sessionUrl, contains('/api/anime/settlar/session'));
    expect(sessionUrl, contains('channel=subhard'));
    expect(
      aniPmEmbedUrlFromSession({
        'embedUrl': 'https://embed.settlar.io/embed/v1?t=x',
      }),
      'https://embed.settlar.io/embed/v1?t=x',
    );
    // A refused/challenge answer names no embed, so
    // the fallback stays honest instead of launching
    // somewhere unexpected.
    expect(aniPmEmbedUrlFromSession({'embedUrl': 'https://anipm.pk/'}), null);
    expect(aniPmEmbedUrlFromSession(null), null);
  });

  test('§919 Anikoto probe taps play to mint the manifest', () {
    // §919 (Okami 2026-12-22 09:52 CST, §918 desktop:
    // «Anikoto tampoco esta embeded», MegaPlay window
    // playing): the probe never tapped play, and with
    // §902 silence neutralizing play() the hidden
    // hls.js player never requested /master.m3u8.
    expect(anikotoStreamProbeJs, contains('tapPlay'));
    expect(anikotoStreamProbeJs, contains('pointerdown'));
    expect(anikotoStreamProbeJs, contains('i % 6 === 0'));
    expect(anikotoStreamProbeJs, contains('.m3u8'));
    expect(
      anikotoStreamFromProbe(
        'stream:https://megaplay.buzz/hls/master.m3u8?t=sub',
      ),
      'https://megaplay.buzz/hls/master.m3u8?t=sub',
    );
  });

  test('§919 megaplay media carries Referer + desktop agent', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://megaplay.buzz/hls/master.m3u8',
    );
    expect(headers?['Referer'], 'https://megaplay.buzz/');
    expect(headers?['User-Agent'], contains('X11; Linux'));
    expect(headers?['User-Agent'], isNot(contains('Mobile')));
    // Embed resolution shares one in-flight chain.
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('_anikotoEmbedInFlight'));
    expect(video, contains('_resolvedAnikotoEmbedUrlOnce'));
  });
}
