import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§948 Hanime probe taps any play poster shape', () {
    expect(hanimeStreamProbeJs, contains('aria-label*="play"'));
    expect(hanimeStreamProbeJs, contains('Video poster'));
    expect(hanimeStreamProbeJs, contains('closest'));
    expect(hanimeStreamProbeJs, contains('localStorage'));
    expect(hanimeStreamProbeJs, contains('none-'));
    expect(hanimeStreamProbeJs, contains('-guest'));
    expect(hanimeStreamProbeJs, contains('i < 72'));
    // §945 visibility presentation inherited.
    expect(hanimeStreamProbeJs, contains('visibilityState'));
    // §932 ad close kept.
    expect(hanimeStreamProbeJs, contains('close ad'));
  });

  test('§948 isolation poster selector broadened', () {
    final String? js = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example-1',
      soloPlayerWindow: true,
    );
    expect(js, isNotNull);
    expect(js, contains('aria-label*="play"'));
  });

  test('§948 probe JS parses', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h948');
    final File f = File('${dir.path}/probe.js');
    await f.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    final ProcessResult r = await Process.run('node', ['--check', f.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
  test('§948 post queues until bridge lands', () {
    final String src = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    expect(src, contains('Queue the answer until the'));
  });
}
