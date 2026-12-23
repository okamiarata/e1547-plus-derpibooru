import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

/// §931 (Okami 2026-12-23 10:21 CST, §926+§928+§929
/// desktop: «Tambien anikoto», MegaPlay window
/// black 0:00/23:40; log 10:22 CST:
/// AnikotoIntegrated leg=hidden-web-session
/// outcome=failed-javascript, megaplay.buzz fresh
/// 980 ms and reused 1178 ms, fallback-window
/// 4772 ms): the probe died by JS error in ~1 s,
/// twice — not the §930 fresh-window timeout.
void main() {
  test('§931 probes parse as wrapped async scripts', () async {
    final Map<String, String> probes = {
      'anikoto': anikotoStreamProbeJs,
      'hanime': hanimeStreamProbeJs,
      'haven': hentaiHavenStreamProbeJs,
      'anipmEmbed': aniPmEmbedStreamProbeJs,
    };
    for (final entry in probes.entries) {
      final File file = File('/tmp/fluffy931_${entry.key}.js');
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

  test('§931 probe JS stays WebKitGTK-compatible', () {
    expect(anikotoStreamProbeJs, isNot(contains('new AbortController')));
    expect(anikotoStreamProbeJs, contains('Promise.race'));
    // Selector death cannot kill the probe.
    expect(anikotoStreamProbeJs, contains('catch (e) { btn = null; }'));
    // enc-only answer falls through to the plain route.
    expect(anikotoStreamProbeJs, contains(r'[^\s'));
  });

  test('§931 evaluate completes with a plain string', () {
    final String web = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    expect(web, contains('})().catch(() => {});'));
    expect(web, contains("'ok';"));
    expect(web, contains('try { \$post; } catch (e) {}'));
  });

  test('§931 direct leg asks both getSources routes', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('if (stream != null) break;'));
    expect(video, contains("'leg': 'embed-resolve'"));
    expect(video, contains("'outcome': 'no-embed'"));
  });

  test('§931 js error detail is sanitized', () {
    final String detail = hiddenSessionJsErrorDetail(
      'javascript_error https://megaplay.buzz/x?token='
      'abcdefghijklmnopqrstuvwxyz0123456789 boom',
    );
    expect(detail, isNot(contains('megaplay.buzz')));
    expect(detail, isNot(contains('abcdefghijklmnopqrstuvwxyz')));
    expect(detail.length, lessThanOrEqualTo(160));
    final String desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    expect(desktop, contains('Hidden web session js error'));
    expect(desktop, contains('acceptWarm'));
  });
}
