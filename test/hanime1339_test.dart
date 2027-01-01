import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Okami 2026-12-31 19:46 CST PC, build §1310–§1321:
  // «En hanime otra vez el video se abrio por fuera y
  // no integrado, con el problema del boton que no deja
  // reproducir, como antes», log VideoOpenTiming
  // kind=hanime outcome=fallback-window resolveMs=41084.
  test('§1339 caller budget reaches the executor', () {
    final String typedef = File(
      'lib/shared/data/website_document.dart',
    ).readAsStringSync();
    final String runner = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Typedef + implementation carry the budget; the
    // hardcoded 40 s no longer caps a named probe.
    expect(typedef, contains('Duration? timeout'));
    expect(runner, contains('Duration? timeout'));
    expect(
      runner,
      contains('timeout: timeout ?? const Duration(seconds: 40)'),
    );
    // Probe helper forwards it and its race covers
    // readiness on top of the script budget.
    expect(video, contains('timeout: timeout,'));
    expect(video, contains('timeout + const Duration(seconds: 20)'));
  });

  test('§1339 warm retry also after a failed attempt', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final int hanime = video.indexOf('case DesktopIntegratedKind.hanime:');
    final int haven = video.indexOf('case DesktopIntegratedKind.hentaiHaven:');
    final String leg = video.substring(hanime, haven);
    // Catch is inside the attempt loop: a timeout on
    // attempt 0 reaches the warm attempt 1 instead of
    // escaping to the fallback window.
    final int loop = leg.indexOf('for (int attempt = 0; attempt < 2;');
    final int innerCatch = leg.indexOf('on Object catch (error)', loop);
    final int breakCheck = leg.indexOf('if (stream != null) break;', loop);
    expect(loop, greaterThanOrEqualTo(0));
    expect(innerCatch, greaterThan(loop));
    expect(breakCheck, greaterThan(innerCatch));
    expect(leg, contains("'attempts': attempts"));
    expect(leg, contains('timeout: const Duration(seconds: 55)'));
    // References untouched, Hanime route intact.
    expect(
      desktopIntegratedKind('https://hanime.tv/videos/hentai/example'),
      DesktopIntegratedKind.hanime,
    );
    expect(
      desktopIntegratedKind('https://www.twitch.tv/example'),
      DesktopIntegratedKind.twitch,
    );
    expect(
      desktopIntegratedKind('https://picarto.tv/example'),
      DesktopIntegratedKind.picarto,
    );
  });

  test('§1339 probe JS parses', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h1339');
    final File probe = File('${dir.path}/probe.js');
    await probe.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    final ProcessResult r = await Process.run('node', ['--check', probe.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}
