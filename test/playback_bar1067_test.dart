import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1067 (Okami, 2026-12-26 00:31 CST, Hanime Android):
// «Sigue bugeada la barra de reproduccion» — detail
// bar 02:28, playback bar 02:11, both playing. A bar
// never paints a stale local position: build reads
// the sounding player and the heartbeat repaints
// unconditionally.
void main() {
  test('§1067 idle bar shows the player position', () {
    expect(
      videoBarSyncedPosition(
        local: const Duration(minutes: 2, seconds: 11),
        player: const Duration(minutes: 2, seconds: 28),
        seeking: false,
        seekAge: Duration.zero,
      ),
      const Duration(minutes: 2, seconds: 28),
    );
  });

  test('§1067 wiring: build reads player, heartbeat repaints', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(
      video,
      contains('if (!seeking) position = widget.player.state.position;'),
    );
    expect(video, contains('§1067'));
    // No conditional repaint gate left in the heartbeat.
    expect(video, isNot(contains('if (synced != position)')));
  });
}
