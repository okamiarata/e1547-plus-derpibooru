import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §963 (Okami 2026-12-24 12:02-12:04 CST PC):
/// Anikoto integrated black 00:00/00:00 (log stream
/// 7.9 s), retry probe failed-timeout 40.1 s ->
/// MegaPlay window; bar bugeada anipm.pk no
/// title/time/line under Anikoto detail.
void main() {
  test('§963 Anikoto stream headers + stall predicate', () {
    final headers = integratedStreamHeaders(DesktopIntegratedKind.anikoto);
    expect(headers['Referer'], 'https://megaplay.buzz/');
    expect(headers['Origin'], 'https://megaplay.buzz');
    expect(headers['User-Agent'], contains('Chrome'));
    expect(integratedStreamHeaders(DesktopIntegratedKind.anipm), isEmpty);
    expect(
      integratedFirstFrameStalled(
        rendered: false,
        position: Duration.zero,
        duration: Duration.zero,
      ),
      isTrue,
    );
    expect(
      integratedFirstFrameStalled(
        rendered: true,
        position: Duration.zero,
        duration: Duration.zero,
      ),
      isFalse,
    );
    expect(
      integratedFirstFrameStalled(
        rendered: false,
        position: Duration.zero,
        duration: const Duration(minutes: 23),
      ),
      isFalse,
    );
  });

  test('§963 probe bounded + watchdog + bar identity', () {
    final embed = File('lib/shared/data/video_embed.dart').readAsStringSync();
    expect(embed, contains('for (let i = 0; i < 56; i++)'));
    expect(embed, contains('findStream(i % 8 === 0)'));
    // other probes keep their own budgets
    final video = File('lib/shared/widget/video.dart').readAsStringSync();
    expect(video, contains("logTiming('stalled-fallback')"));
    expect(video, contains('integratedStreamHeaders(desktopIntegratedKind'));
    expect(video, contains('integratedPlayerForUrl'));
    final playlist = File('lib/studio/widget/playlist.dart').readAsStringSync();
    expect(playlist, contains('playbackExpanded.value = false'));
    expect(playlist, contains('integratedPlayerForUrl(key)'));
  });

  test('§963 clear/start reset expanded layout', () {
    playbackExpanded.value = true;
    final session = PlaylistPlayback();
    addTearDown(session.dispose);
    session.clear();
    expect(playbackExpanded.value, isFalse);
  });
}
