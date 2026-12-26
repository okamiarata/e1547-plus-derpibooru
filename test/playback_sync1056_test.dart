import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1056 (Okami, 2026-12-25 22:22 CST, Hanime Android):
// «Si muevo la barra de reproduccion debajo del video
// no se sincroniza con la de abajo» — detail bar at
// 10:13, playback bar still at 00:44. One shared
// position across every VideoBar over the player.
void main() {
  test('§1056 idle bar adopts the player position', () {
    expect(
      videoBarSyncedPosition(
        local: const Duration(seconds: 44),
        player: const Duration(minutes: 10, seconds: 13),
        seeking: false,
        seekAge: Duration.zero,
      ),
      const Duration(minutes: 10, seconds: 13),
    );
  });

  test('§1056 active drag keeps its local position', () {
    expect(
      videoBarSyncedPosition(
        local: const Duration(minutes: 10, seconds: 13),
        player: const Duration(seconds: 44),
        seeking: true,
        seekAge: const Duration(milliseconds: 400),
      ),
      const Duration(minutes: 10, seconds: 13),
    );
  });

  test('§1056 latched seek self-heals to shared position', () {
    expect(
      videoBarSyncedPosition(
        local: const Duration(seconds: 44),
        player: const Duration(minutes: 10, seconds: 13),
        seeking: true,
        seekAge: const Duration(seconds: 5),
      ),
      const Duration(minutes: 10, seconds: 13),
    );
  });

  test('§1056 wiring: heartbeat + bar icon reads player', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('videoBarSyncedPosition'));
    expect(video, contains('Timer.periodic'));
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('embed && player != null'));
    expect(playlist, contains('session.embedPaused = playing'));
  });
}
