import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §966 (Okami 2026-12-24 12:30-12:31 CST PC,
/// build §950-§964 desktop 51642043257: «Anioto
/// aun se reproduce por fuera», MegaPlay window
/// playing; log AnikotoIntegrated
/// leg=hidden-web-session
/// outcome=ReferenceError Can't find variable:
/// deep, hidden session ok 4.9 s,
/// fallback-window 8.0 s): §963 bounded the poll
/// with findStream(i % 8 === 0) and the body
/// reads `deep`, but the definition never took
/// the parameter — every poll died, no stream
/// posted, honest window. node --check (§931)
/// parses free variables fine, so this round
/// EXECUTES the probe under node with stubs.
void main() {
  test('§966 anikoto findStream takes deep, sisters clean', () {
    expect(anikotoStreamProbeJs, contains('const findStream = (deep) => {'));
    expect(anikotoStreamProbeJs, contains('findStream(i % 8 === 0)'));
    // Sister probes audited: any probe reading
    // `deep` defines findStream taking it.
    for (final String probe in [
      aniPmEmbedProbeJs,
      aniPmEmbedStreamProbeJs,
      hanimeStreamProbeJs,
      hentaiHavenStreamProbeJs,
    ]) {
      if (probe.contains('if (!deep)')) {
        expect(probe, contains('const findStream = (deep) => {'));
      }
    }
  });

  test('§966 probes parse + anikoto probe runs, posts stream', () async {
    final Map<String, String> probes = {
      'anikoto': anikotoStreamProbeJs,
      'hanime': hanimeStreamProbeJs,
      'haven': hentaiHavenStreamProbeJs,
      'anipmEmbed': aniPmEmbedStreamProbeJs,
      'anipmPage': aniPmEmbedProbeJs,
    };
    for (final entry in probes.entries) {
      final File file = File('/tmp/fluffy966_${entry.key}.js');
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
        return;
      }
      expect(result.exitCode, 0, reason: '${entry.key}: ${result.stderr}');
    }
    // Execute the Anikoto probe with a stub page
    // whose player already requested its manifest:
    // first poll must post the stream, never die
    // on a free variable.
    final File run = File('/tmp/fluffy966_run.js');
    run.writeAsStringSync(
      'global.window = globalThis;\n'
      'global.HTMLMediaElement = function() {};\n'
      'global.Event = function(type) { this.type = type; };\n'
      'global.document = {\n'
      '  querySelector: () => null,\n'
      '  querySelectorAll: () => [],\n'
      '  documentElement: {innerHTML: ""},\n'
      '  dispatchEvent: () => true,\n'
      '};\n'
      'global.performance = {\n'
      '  getEntriesByType: () => [\n'
      '    {name: "https://cdn.example/master.m3u8"}],\n'
      '  setResourceTimingBufferSize: () => {},\n'
      '};\n'
      'global.localStorage = {length: 0};\n'
      'global.sessionStorage = {length: 0};\n'
      '(async () => {\n'
      'const post = (value) => console.log("POST:" + value);\n'
      'try {\n$anikotoStreamProbeJs\n'
      '} catch (e) { console.log("THREW:" + e); }\n'
      '})();\n',
    );
    final ProcessResult result = await Process.run('node', [run.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      '${result.stdout}',
      contains('POST:stream:https://cdn.example/master.m3u8'),
    );
    expect('${result.stdout}', isNot(contains('THREW')));
    expect('${result.stdout}', isNot(contains('deep')));
  });
}
