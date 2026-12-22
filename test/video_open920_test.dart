import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §920 (Okami 2026-12-22 10:13 CST, §918 desktop:
/// «Y en general siento que estan tardando mas en
/// abrir los videos, no se si es la app o el
/// internet»): since §915-§918 every integrated open
/// first stands in the hidden web session, and that
/// path stacked waits — one global queue for every
/// host, readiness only after the page's full
/// ad/tracker load plus 2 s probe sleeps, a double
/// navigation on a fresh window, Dart legs with three
/// stacked 8 s timeouts, sequential Bilibili mirror
/// probes. Each wait is cut in the shared helper, and
/// open timing is logged so app vs network is
/// measurable in the next exported log.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('§920 hidden session queue is per host', () {
    final String desktop = read('lib/post/data/philomena_desktop.dart');
    expect(desktop, contains('Map<String, SequentialQueue> _queues'));
    expect(desktop, contains('_queueFor(host).run'));
    expect(desktop, isNot(contains('static final SequentialQueue _queue =')));
  });

  test('§920 probes start before the page finishes loading', () {
    final String desktop = read('lib/post/data/philomena_desktop.dart');
    final String web = read('lib/post/data/furaffinity_web.dart');
    // Stream probes + JSON fetches opt out of the full
    // load wait; document read / fav toggle keep it.
    expect('waitForLoad: false'.allMatches(web).length, 2);
    expect(desktop, contains("document.readyState === 'loading'"));
    expect(desktop, contains('bool waitForLoad = true'));
    // Probe sleep 500 ms, not 2 s.
    expect(desktop, isNot(contains('Duration(seconds: 2)')));
    // Fresh window created straight on the target page:
    // no home launch + reload on first video per host.
    expect(desktop, contains('initialUrl: url'));
    expect(desktop, contains('if (!existed)'));
    // Redirect settle does not burn the whole wait.
    expect(desktop, contains('sawLoading'));
  });

  test('§920 embed legs carry one overall deadline', () {
    final String video = read('lib/shared/widget/video.dart');
    expect(video, contains('Future<String?> _fetchEmbedBody('));
    expect('timeout(const Duration(seconds: 8))'.allMatches(video).length, 1);
    // Bilibili mirrors probe in parallel, pick in order.
    expect(video, contains('Future.wait(['));
    expect(video, contains('_probeBilibiliStream(candidate)'));
  });

  test('§920 stream probes poll at 250 ms, same ceilings', () {
    for (final String probe in [
      anikotoStreamProbeJs,
      hanimeStreamProbeJs,
      hentaiHavenStreamProbeJs,
    ]) {
      expect(probe, contains('setTimeout(resolve, 250)'));
      expect(probe, isNot(contains('setTimeout(resolve, 500)')));
    }
    expect(anikotoStreamProbeJs, contains('i < 96'));
    expect(hanimeStreamProbeJs, contains('i < 120'));
    expect(hentaiHavenStreamProbeJs, contains('i < 120'));
    // Haven names its player iframe after ~5 s now.
    expect(hentaiHavenStreamProbeJs, contains('i === 20'));
  });

  test('§920 open timing is logged without URLs', () {
    final String video = read('lib/shared/widget/video.dart');
    expect(video, contains("Logger('VideoOpenTiming')"));
    expect(video, contains("'resolveMs'"));
    expect(video, contains("'openMs'"));
    expect(video, contains("logTiming('fallback-window')"));
    final String desktop = read('lib/post/data/philomena_desktop.dart');
    expect(desktop, contains("'Hidden web session leg'"));
    expect(desktop, contains("'ms': watch.elapsedMilliseconds"));
  });
}
