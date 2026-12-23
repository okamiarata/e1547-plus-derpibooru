import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §930 (Okami 2026-12-23 10:14 CST, §926+§928+§929
/// desktop: «Anipm aun se abre por fuera», Player
/// embed.settlar.io window playing solo-player):
/// the window proves the embed resolved, so the
/// death is the embed-session stream leg. The
/// embed page itself plays there, so a hidden
/// embed-page probe reads its HLS, and a fast
/// hidden fetch death retries once (§928 shape).
void main() {
  test('§930 embed probe starts muted, stream only', () {
    expect(aniPmEmbedStreamProbeJs, contains('startMuted()'));
    expect(
      aniPmEmbedStreamProbeJs,
      contains('delete HTMLMediaElement.prototype.play'),
    );
    expect(aniPmEmbedStreamProbeJs, contains('v.muted = true'));
    expect(aniPmEmbedStreamProbeJs, contains("post('stream:' + stream)"));
    expect(aniPmEmbedStreamProbeJs, contains("post('error:none')"));
    // Never names the embed itself: that would loop
    // resolution instead of naming a stream.
    expect(aniPmEmbedStreamProbeJs, isNot(contains("post('embed:")));
    expect(
      aniPmStreamFromProbe('stream:https://media.settlar.io/hls/master.m3u8'),
      'https://media.settlar.io/hls/master.m3u8',
    );
  });

  test('§930 probe leg wired after streamless session', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('script: aniPmEmbedStreamProbeJs'));
    expect(video, contains("'leg': 'hidden-embed-probe'"));
    expect(video, contains('pageUrl: embed'));
    // Classified outcome, never a bare failed.
    expect(
      video,
      contains(
        "'leg': 'hidden-embed-probe',\n"
        "                'outcome': hiddenSessionFailureOutcome(error)",
      ),
    );
    // References untouched: Bilibili/Picarto legs stay.
    expect(video, contains('_fetchBilibiliJson'));
    expect(video, contains('picartoStreamFromDetailData'));
  });

  test('§930 fresh-window timeout retries once, shared', () {
    // Log 2026-12-23 10:15 CST: first run-script on
    // a fresh window failed-timeout ~30 s
    // (embed.settlar.io/anipm.pk/toonkotsu/tiktok),
    // next leg on the warm window ok ~200 ms.
    final String desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    expect(desktop, contains('_runScriptFreshRetry'));
    expect(desktop, contains('on TimeoutException'));
    expect(desktop, contains('if (!freshWindow) return _runScript'));
    // Both entry points share it: run + navigate.
    expect('_runScriptFreshRetry('.allMatches(desktop).length, 3);
    expect(desktop, contains('freshWindow: !existed'));
    expect(desktop, contains('freshWindow: true'));
  });

  test('§930 hidden embed-session fetch fast retry', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('Future<String> fetchOnce()'));
    expect(video, contains('if (watch.elapsed > const Duration(seconds: 10))'));
    // Sister probes keep the shared fast retry.
    expect(
      '_runProbeWithFastRetry'.allMatches(video).length,
      greaterThanOrEqualTo(5),
    );
  });
}
