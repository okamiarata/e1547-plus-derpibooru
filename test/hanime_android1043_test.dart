import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1043 black-with-audio integrated stage is stalled', () {
    // Okami 2026-12-25 20:41 CST Android Hanime:
    // black after skipping the ad, bar playing.
    // Audio advancing proved playback to the old
    // watchdog, so nothing ever fell back.
    expect(
      integratedFirstFrameStalled(
        rendered: false,
        position: const Duration(seconds: 30),
        duration: const Duration(minutes: 20),
        surfaceAttached: true,
      ),
      isTrue,
    );
    // Bar-only / signal spent keeps §648: advancing
    // playback without a surface is not a failure.
    expect(
      integratedFirstFrameStalled(
        rendered: false,
        position: const Duration(seconds: 30),
        duration: const Duration(minutes: 20),
      ),
      isFalse,
    );
    // A painted frame is never stalled.
    expect(
      integratedFirstFrameStalled(
        rendered: true,
        position: const Duration(seconds: 30),
        duration: const Duration(minutes: 20),
        surfaceAttached: true,
      ),
      isFalse,
    );
    // §963 shape unchanged: nothing at all.
    expect(
      integratedFirstFrameStalled(
        rendered: false,
        position: Duration.zero,
        duration: Duration.zero,
      ),
      isTrue,
    );
  });

  test('§1043 probe prefers episode /hls/ over the ad stream', () {
    // The preroll .m3u8 loads before the handshake
    // mints hanime.tv/hls/<id>/<token> (HAR §1003)
    // and need not say «preroll» in its URL.
    expect(hanimeStreamProbeJs, contains('const episode = names.find'));
    expect(
      hanimeStreamProbeJs.indexOf('const episode'),
      lessThan(hanimeStreamProbeJs.indexOf('return master || names[0]')),
    );
    // Generic .m3u8 only on a deep poll, after the
    // ad skip/close had its chance.
    expect(hanimeStreamProbeJs, contains('if (deep) {'));
    // The playing <video> during the preroll is the
    // ad: cheap polls accept only the /hls/ shape.
    expect(
      hanimeStreamProbeJs,
      contains('the playing <video> during the preroll'),
    );
    expect(
      hanimeStreamFromProbe('stream:https://hanime.tv/hls/3427/token'),
      'https://hanime.tv/hls/3427/token',
    );
  });

  test('§1043 fallback watchdog unhides the main video', () {
    // Site keeps the main <video> display:none
    // inside the isolated box while the preroll
    // paints; after the skip only audio remained.
    final String? script = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example',
    );
    expect(script, contains('never stay display:none'));
    expect(script, contains("node.style.display = 'block'"));
    // References keep their isolation untouched in
    // shape: the watchdog only clears display on a
    // playing non-ad video inside the box.
    expect(script, contains('window.__fluffyUnisolated'));
  });

  test('§1043 probe and isolation JS parse', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h1043');
    final File probe = File('${dir.path}/probe.js');
    await probe.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    ProcessResult r = await Process.run('node', ['--check', probe.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final File isolation = File('${dir.path}/isolation.js');
    await isolation.writeAsString(
      episodePlayerIsolationJs('https://hanime.tv/videos/hentai/example')!,
    );
    r = await Process.run('node', ['--check', isolation.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}
