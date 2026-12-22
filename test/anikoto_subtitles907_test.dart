import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §907 (Okami 2026-12-22 00:39 CST probando §901):
/// «Los subtitulos de anikoto estan desincronizados».
/// Verified live guest on the captured episode
/// (Beastars ep. 1): sub and dub serve the same
/// caption file (identical eng-2.vtt, 261 cues, last
/// cue ends 1295.87 s = the sub outro start 1296),
/// but the dub timeline is shorter (outro 1280–1360
/// vs sub 1296–1385), so Dubbed captions run late
/// against the audio and no answer the site gives
/// names where the dub cut sits. The fix is a
/// subtitle sync adjustment per episode and version
/// (- earlier, + later), shared by Anikoto and AniPM.
void main() {
  test('§907 offset steps clamp and round to half seconds', () {
    expect(subtitleOffsetAfter(0, -5), -5);
    expect(subtitleOffsetAfter(-5, -5), -10);
    expect(subtitleOffsetAfter(-15.5, -0.5), -16);
    expect(subtitleOffsetAfter(-16, 0.5), -15.5);
    expect(subtitleOffsetAfter(59, 5), 60);
    expect(subtitleOffsetAfter(-59, -5), -60);
    expect(subtitleOffsetAfter(0.24, 0), 0);
  });

  test('§907 offset label carries the direction sign', () {
    expect(subtitleOffsetLabel(0), '0 s');
    expect(subtitleOffsetLabel(-16), '-16.0 s');
    expect(subtitleOffsetLabel(0.5), '+0.5 s');
    expect(subtitleOffsetLabel(-5), '-5.0 s');
  });

  test('§907 cue shift is delta-based and watched', () {
    final String js = subtitleOffsetJs(-16);
    expect(js, contains('window.__fluffySubtitleOffset = -16'));
    // Delta from the offset already applied to the
    // track: repeated adjustments never compound.
    expect(js, contains('t.__fluffyOffset'));
    expect(js, contains('var delta = wanted - applied'));
    expect(js, contains('cue.startTime'));
    expect(js, contains('cue.endTime'));
    // Only caption/subtitle tracks shift.
    expect(js, contains("'captions'"));
    // Late-mounted / reloaded tracks (language switch
    // in the player's own menu) get shifted too.
    expect(js, contains('setInterval(apply, 1000)'));
    expect(subtitleOffsetJs(0), contains('= 0'));
  });

  test('§907 controls and surfaces are wired', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Per episode + version state, shared surfaces.
    expect(video, contains('_subtitleOffsets'));
    expect(video, contains(r"'$key:${episodeLangOf(_url)}'"));
    // Step chips + reset chip in the episode controls.
    expect(
      video,
      contains('for (final double step in const [-5, -0.5, 0.5, 5])'),
    );
    expect(video, contains('_chooseSubtitleOffset(step)'));
    expect(video, contains('_chooseSubtitleOffset(0)'));
    // Applied on integrated (mpv sub-delay), WebView
    // and desktop window (cue shift), and re-applied
    // after a version switch loads.
    expect(video, contains("setProperty('sub-delay'"));
    expect(video, contains('setSubtitleDelay(_subtitleOffset)'));
    expect(video, contains('subtitleOffsetJs(offset)'));
    expect(video, contains('js.write(subtitleOffsetJs(offset))'));
  });
}
