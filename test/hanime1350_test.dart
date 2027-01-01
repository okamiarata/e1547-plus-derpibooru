import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Okami 2026-12-31 21:03 CST PC, build
  // §1322–§1343: «sigue sin reproducirse bien
  // hanime», fallback window dead poster again.
  test('§1350 warm second probe does not reload', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final int hanime = video.indexOf('case DesktopIntegratedKind.hanime:');
    final int haven = video.indexOf('case DesktopIntegratedKind.hentaiHaven:');
    final String leg = video.substring(hanime, haven);
    // Attempt 1 stands on the warm page; attempt 0
    // still navigates and waits for load.
    expect(leg, contains('reuseStandingPage: attempt > 0'));
    expect(leg, contains('waitForLoad: philomenaDesktopWebView'));
    // Helper routes standing runs to the standing
    // runner, others to the navigating runner.
    expect(video, contains('websiteStandingPageScriptRunner'));
    expect(video, contains('bool reuseStandingPage = false'));
  });

  test('§1350 standing runner wired both executors', () {
    final String doc = File(
      'lib/shared/data/website_document.dart',
    ).readAsStringSync();
    final String runner = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    final String mobile = File(
      'lib/post/data/philomena_web.dart',
    ).readAsStringSync();
    final String host = File(
      'lib/post/widget/philomena_webview.dart',
    ).readAsStringSync();
    expect(doc, contains('WebsiteStandingPageScriptRunner'));
    expect(runner, contains('runStandingPageScript'));
    expect(host, contains('runStandingPageScript'));
    // Desktop: ready existing window runs in place,
    // logged standing; no launch on that branch.
    final int standing = desktop.indexOf("'standing': true");
    expect(standing, greaterThan(0));
    expect(
      desktop.substring(standing - 600, standing),
      contains('reuseStandingPage && entry.ready'),
    );
    // §1350 log amendment attempts=2
    // failed-timeout: evaluates are bounded, a
    // hung evaluate still awaits the bridge.
    expect(desktop, contains('static Future<Object?> _evaluate('));
    expect(
      desktop,
      contains('webview.evaluateJavaScript(script).timeout(timeout)'),
    );
    expect(desktop, contains('waiting for the bridge answer instead'));
    // Mobile: only the same host+path page reuses.
    expect(mobile, contains('standing.host == wanted.host'));
    expect(mobile, contains('standing.path == wanted.path'));
    // References untouched.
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

  test('§1350 probe hands page back to silence', () async {
    expect(hanimeStreamProbeJs, contains('const finish ='));
    expect(hanimeStreamProbeJs, contains('window.__fluffyProbeMuted = false'));
    expect(hanimeStreamProbeJs, contains("finish('stream:' + stream)"));
    expect(hanimeStreamProbeJs, isNot(contains("post('stream:")));
    final Directory dir = await Directory.systemTemp.createTemp('h1350');
    final File probe = File('${dir.path}/probe.js');
    await probe.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    final ProcessResult r = await Process.run('node', ['--check', probe.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    // Execute finish path with stubs: stream in
    // performance entries posts and pauses.
    final File run = File('${dir.path}/run.js');
    await run.writeAsString('''
let posted = ''; let paused = false;
global.window = global;
global.document = {
  querySelector: () => null,
  querySelectorAll: (sel) => sel === 'video'
    ? [{pause: () => { paused = true; }}] : [],
  dispatchEvent: () => {},
};
global.performance = {
  getEntriesByType: () => [{name: 'https://hanime.tv/hls/1/tok'}],
  setResourceTimingBufferSize: () => {},
};
global.Event = class {};
global.HTMLMediaElement = {prototype: {}};
async function probe(post) {
$hanimeStreamProbeJs
}
probe((v) => { posted = v; }).then(() => {
  if (posted !== 'stream:https://hanime.tv/hls/1/tok') {
    console.error('posted=' + posted); process.exit(1);
  }
  if (!paused || window.__fluffyProbeMuted !== false) {
    console.error('silence not restored'); process.exit(1);
  }
});
''');
    final ProcessResult r2 = await Process.run('node', [run.path]);
    expect(r2.exitCode, 0, reason: '${r2.stderr}');
  });
}
