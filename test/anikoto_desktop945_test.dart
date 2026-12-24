import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §945 (Okami 2026-12-24 04:01 CST, PC §934–§936:
/// «Anipm ya sale bien e integrado, pero anikoto
/// sigue reproduciendo por fuera en pc», MegaPlay
/// window playing 0:01/23:45): AniPM integrated
/// verdict good; Anikoto still falls to the §852
/// window. No new log yet, so the probe gains the
/// visibility presentation a hidden-window player
/// may gate its manifest on, storage/element scans
/// for the decrypted source, and a named no-stream
/// outcome for the next exported log.
void main() {
  test('§945 hidden probe presents page as visible', () {
    expect(hiddenProbeMutedPlayJs, contains("'visibilityState'"));
    expect(hiddenProbeMutedPlayJs, contains('visibilitychange'));
    expect(
      hiddenProbeMutedPlayJs,
      contains('setResourceTimingBufferSize(1000)'),
    );
    // Shared by the sibling probes, references untouched.
    expect(anikotoStreamProbeJs, contains('visibilitychange'));
    expect(hanimeStreamProbeJs, contains('visibilitychange'));
    expect(hentaiHavenStreamProbeJs, contains('visibilitychange'));
  });

  test('§945 Anikoto probe scans storage and video element', () {
    expect(anikotoStreamProbeJs, contains('localStorage'));
    expect(anikotoStreamProbeJs, contains('sessionStorage'));
    expect(anikotoStreamProbeJs, contains('Object.keys(el)'));
  });

  test('§945 no-stream outcome names the leg state', () {
    expect(anikotoStreamProbeJs, contains("post('error:none-' + probeFlags)"));
    expect(anikotoStreamProbeJs, contains("probeFlags += '-enc'"));
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains("substring('error:'.length)"));
  });

  test('§945 probes still parse as wrapped async scripts', () async {
    final Map<String, String> probes = {
      'anikoto': anikotoStreamProbeJs,
      'hanime': hanimeStreamProbeJs,
      'haven': hentaiHavenStreamProbeJs,
      'anipmEmbed': aniPmEmbedStreamProbeJs,
    };
    for (final entry in probes.entries) {
      final File file = File('/tmp/fluffy945_${entry.key}.js');
      file.writeAsStringSync(
        '(async () => {\n'
        'const post = (value) => {};\n'
        'try {\n${entry.value}\n} catch (e) {}\n'
        '})().catch(() => {});\n'
        "'ok';\n",
      );
      final ProcessResult result = await Process.run('node', [
        '--check',
        file.path,
      ]);
      if (result.exitCode != 0 && '${result.stderr}'.contains('not found')) {
        continue;
      }
      expect(result.exitCode, 0, reason: '${entry.key}: ${result.stderr}');
    }
  });
}
