import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Okami 2026-12-26 10:27 CST PC: «Recuerdas que
  // hanime ya se reproduce bien y hasta integrado en
  // android? En pc aun se abre por fuera y sigue
  // trabado en el thumbnail, asi que intenta replicar
  // lo que hiciste con hanime en android pero en pc».
  test('§1070 PC probe waits finished load like Android', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final String runner = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    final String typedef = File(
      'lib/shared/data/website_document.dart',
    ).readAsStringSync();
    // Android gate is onPageFinished; desktop opts in
    // only for Hanime, references keep §920 early start.
    expect(video, contains('waitForLoad: philomenaDesktopWebView'));
    expect(typedef, contains('bool waitForLoad'));
    expect(runner, contains('waitForLoad: waitForLoad'));
    expect(runner, contains('bool waitForLoad = false'));
  });

  test('§1070 warm retry before fallback window', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final int hanime = video.indexOf('case DesktopIntegratedKind.hanime:');
    final int haven = video.indexOf('case DesktopIntegratedKind.hentaiHaven:');
    final String leg = video.substring(hanime, haven);
    expect(leg, contains('for (int attempt = 0; attempt < 2; attempt++)'));
    expect(leg, contains("'stream-retry'"));
    expect(leg, contains('script: hanimeStreamProbeJs'));
    // Same HAR /hls/ shape Android plays (§1003/§1043).
    expect(
      hanimeStreamFromProbe('stream:https://hanime.tv/hls/3427/token'),
      'https://hanime.tv/hls/3427/token',
    );
    expect(
      desktopIntegratedKind('https://hanime.tv/videos/hentai/example'),
      DesktopIntegratedKind.hanime,
    );
    // References untouched: still their own kinds.
    expect(
      desktopIntegratedKind('https://www.twitch.tv/example'),
      DesktopIntegratedKind.twitch,
    );
    expect(
      desktopIntegratedKind('https://picarto.tv/example'),
      DesktopIntegratedKind.picarto,
    );
  });

  test('§1070 probe JS parses', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h1070');
    final File probe = File('${dir.path}/probe.js');
    await probe.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    final ProcessResult r = await Process.run('node', ['--check', probe.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}
