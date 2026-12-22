import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §917 (Okami 2026-12-22 02:03 CST, §914 desktop:
/// «Hanime no esta embeded y sigue sin dejar
/// reproducir en escritorio», HTVPlayer poster
/// fullscreen in the §852 window): the episode page
/// names no stream — its sources ride the signed
/// handshake x-token (site bundle verified
/// 2026-12-22) — so the episodeHtml leg always fell
/// back to the window, where the poster never
/// started playback even re-clicked (§909) and the
/// session-refresh dialog was isolated away.
void main() {
  const String hanime =
      'https://hanime.tv/videos/hentai/muramata-san-no-aijou-1';

  test('§917 Hanime episode routes integrated, pages do not', () {
    expect(desktopIntegratedKind(hanime), DesktopIntegratedKind.hanime);
    expect(desktopIntegratedKind('https://hanime.tv/'), isNull);
    expect(desktopIntegratedKind('https://hanime.tv/browse/images'), isNull);
    // Sisters keep their routes.
    // §918: Haven routes its own probe leg now.
    expect(
      desktopIntegratedKind('https://hentaihaven.xxx/watch/example/'),
      DesktopIntegratedKind.hentaiHaven,
    );
    expect(
      desktopIntegratedKind('https://anikoto.cz/watch/beastars-zyxna/ep-1'),
      DesktopIntegratedKind.anikoto,
    );
  });

  test('§917 probe taps poster and reads player playlist', () {
    expect(hanimeStreamProbeJs, contains('Play video'));
    expect(hanimeStreamProbeJs, contains('pointerdown'));
    expect(hanimeStreamProbeJs, contains('getEntriesByType'));
    expect(hanimeStreamProbeJs, contains('.m3u8'));
    expect(hanimeStreamProbeJs, contains("post('stream:'"));
    expect(hanimeStreamProbeJs, contains('error:session-modal'));
    // Only https HLS/mp4 answers count as a stream.
    expect(
      hanimeStreamFromProbe('stream:https://hanime-cdn.com/v/master.m3u8?t=x'),
      'https://hanime-cdn.com/v/master.m3u8?t=x',
    );
    expect(
      hanimeStreamFromProbe('stream:https://hanime-cdn.com/v/ep.mp4'),
      'https://hanime-cdn.com/v/ep.mp4',
    );
    expect(hanimeStreamFromProbe('error:session-modal'), isNull);
    expect(hanimeStreamFromProbe('error:none'), isNull);
    expect(hanimeStreamFromProbe('stream:blob:https://hanime.tv/1'), isNull);
    expect(hanimeStreamFromProbe('stream:https://hanime.tv/videos/x'), isNull);
  });

  test('§917 integrated wiring + window fallback stays', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('DesktopIntegratedKind.hanime'));
    expect(video, contains('hanimeStreamProbeJs'));
    expect(video, contains('HanimeIntegrated probe leg'));
  });

  test('§917 isolation never hides dialogs, poster pointer tap', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    // Session-refresh dialog survives isolation.
    expect(js, contains('isDialog'));
    expect(js, contains('dialog[open]'));
    // Poster tap is the full pointer sequence.
    expect(js, contains("PointerEvent('pointerdown'"));
    expect(js, contains("PointerEvent('pointerup'"));
    // §909 throttled re-click intact.
    expect(js, contains('__fluffyPosterClickAt'));
  });

  test('§917 Hanime media carries site Referer + desktop agent', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://hanime-cdn.com/videos/master.m3u8?t=x',
    );
    expect(headers?['Referer'], 'https://hanime.tv/');
    expect(headers?['User-Agent'], contains('X11; Linux'));
    expect(headers?['User-Agent'], isNot(contains('Mobile')));
  });
}
