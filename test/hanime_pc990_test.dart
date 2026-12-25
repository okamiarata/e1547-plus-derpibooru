import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§990 silence pause held off while Hanime probe muted', () {
    // Silence still mutes, but does not pause a
    // probe-held page (preroll gates handshake).
    expect(hiddenWebSessionSilenceJs, contains('__fluffyProbeMuted'));
    expect(
      hiddenWebSessionSilenceJs,
      contains('if (!window.__fluffyProbeMuted) v.pause();'),
    );
    // Hanime probe holds the flag before tapping.
    expect(hanimeStreamProbeJs, contains('window.__fluffyProbeMuted = true'));
    expect(
      hanimeStreamProbeJs.indexOf('__fluffyProbeMuted = true'),
      lessThan(hanimeStreamProbeJs.indexOf('tapPoster();')),
    );
    // Outcome names handshake status with taps.
    expect(hanimeStreamProbeJs, contains("'-hs' + hs"));
    expect(hanimeStreamProbeJs, contains('handshake'));
  });

  test('§990 Hanime dead isolated poster hands page back', () {
    final String? js = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example-1',
      soloPlayerWindow: true,
    );
    expect(js, isNotNull);
    expect(js, contains('hanimeDead'));
    expect(js, contains('posterVisible(posterNow)) || hanimeDead'));
    // §981 auto-tap cap kept.
    expect(js, contains('__fluffyPosterClicks || 0) >= 6'));
  });

  test('§990 probe, silence and isolation JS parse', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h990');
    final File probe = File('${dir.path}/probe.js');
    await probe.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    ProcessResult r = await Process.run('node', ['--check', probe.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final File iso = File('${dir.path}/iso.js');
    await iso.writeAsString(
      '$hiddenWebSessionSilenceJs\n'
      '${episodePlayerIsolationJs('https://hanime.tv/videos/hentai/example-1', soloPlayerWindow: true) ?? ''}',
    );
    r = await Process.run('node', ['--check', iso.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}
