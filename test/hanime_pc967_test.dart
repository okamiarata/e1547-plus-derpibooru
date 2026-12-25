import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§967 probe deep scan bounded, outcome named', () {
    // §981 superseded the §967 poll shape.
    expect(hanimeStreamProbeJs, contains('findStream(i === 24 || i === 64)'));
    expect(hanimeStreamProbeJs, contains('elementFromPoint'));
    expect(hanimeStreamProbeJs, contains('-taps'));
    // §948/§932 kept.
    expect(hanimeStreamProbeJs, contains('< 24000'));
    expect(hanimeStreamProbeJs, contains('close ad'));
  });

  test('§967 isolation taps topmost overlay, never hides video', () {
    final String? js = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example-1',
      soloPlayerWindow: true,
    );
    expect(js, isNotNull);
    expect(js, contains('elementFromPoint'));
    expect(js, contains("poster.tagName !== 'VIDEO'"));
    expect(js, contains('cands.sort'));
  });

  test('§967 probe and isolation JS parse', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h967');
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
