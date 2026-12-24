import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§964 probe taps poster surface shape', () {
    expect(hanimeStreamProbeJs, contains('video[poster]'));
    expect(hanimeStreamProbeJs, contains('[class*="poster" i]'));
    // §948/§932 kept.
    expect(hanimeStreamProbeJs, contains('i < 72'));
    expect(hanimeStreamProbeJs, contains('close ad'));
  });

  test('§964 isolation clicks Hanime poster surface', () {
    final String? js = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example-1',
      soloPlayerWindow: true,
    );
    expect(js, isNotNull);
    expect(js, contains('hanime'));
    expect(js, contains('video[poster]'));
  });

  test('§964 probe JS parses', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h964');
    final File f = File('${dir.path}/probe.js');
    await f.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    final ProcessResult r = await Process.run('node', ['--check', f.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}
