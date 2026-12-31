import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1247 probe: explicit refusal only, inconclusive keeps stream', () {
    expect(integratedStreamProbeRefused(403), isTrue);
    expect(integratedStreamProbeRefused(404), isTrue);
    expect(integratedStreamProbeRefused(200), isFalse);
    expect(integratedStreamProbeRefused(206), isFalse);
    // Probe could not run: never a refusal (§916).
    expect(integratedStreamProbeRefused(null), isFalse);
  });

  test('§1247 wiring: minted pair probed, refused leg falls through', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('_probeIntegratedStream(resolved.stream'));
    expect(video, contains('_probeIntegratedStream(resolved.audio!'));
    expect(video, contains('integratedStreamProbeRefused'));
    expect(video, contains("-refused-"));
    // Bilibili §916 probe keeps its host-shaped headers.
    expect(video, contains('mediaHttpHeaders(stream)'));
    // References untouched.
    expect(
      desktopIntegratedKind('https://picarto.tv/somechannel'),
      DesktopIntegratedKind.picarto,
    );
    expect(
      desktopIntegratedKind('https://www.twitch.tv/somechannel'),
      DesktopIntegratedKind.twitch,
    );
    expect(
      desktopIntegratedKind('https://www.bilibili.com/video/BV1DjmmzXEaG/'),
      DesktopIntegratedKind.bilibili,
    );
    expect(
      desktopIntegratedKind('https://www.youtube.com/watch?v=abcdefghijk'),
      DesktopIntegratedKind.youtube,
    );
  });
}
