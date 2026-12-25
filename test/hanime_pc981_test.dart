import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§981 probe deadline, tap first, deep scan bounded', () {
    expect(hanimeStreamProbeJs, contains('probeStart'));
    expect(hanimeStreamProbeJs, contains('< 24000'));
    expect(hanimeStreamProbeJs, contains('findStream(i === 24 || i === 64)'));
    expect(hanimeStreamProbeJs, contains('html.indexOf(ext)'));
    expect(hanimeStreamProbeJs, contains('slice(0, 300)'));
    expect(hanimeStreamProbeJs, contains('tapCount < 8'));
    // Outcome still named with taps, ad close kept.
    expect(hanimeStreamProbeJs, contains('-taps'));
    expect(hanimeStreamProbeJs, contains('close ad'));
    // Tap lands before the first scan.
    expect(
      hanimeStreamProbeJs.indexOf('tapPoster();'),
      lessThan(hanimeStreamProbeJs.indexOf('findStream(i === 24')),
    );
  });

  test('§981 isolation leaves stage for hand tap', () {
    final String? js = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example-1',
      soloPlayerWindow: true,
    );
    expect(js, isNotNull);
    expect(js, contains('__fluffyPosterClicks || 0) >= 6'));
    expect(js, contains('!(ok && posterVisible(posterNow))'));
    // §967 topmost overlay tap kept.
    expect(js, contains('elementFromPoint'));
  });

  test('§981 probe and isolation JS parse', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h981');
    final File probe = File('${dir.path}/probe.js');
    await probe.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    ProcessResult r = await Process.run('node', ['--check', probe.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final File iso = File('${dir.path}/iso.js');
    await iso.writeAsString(
      episodePlayerIsolationJs(
            'https://hanime.tv/videos/hentai/example-1',
            soloPlayerWindow: true,
          ) ??
          '',
    );
    r = await Process.run('node', ['--check', iso.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}
