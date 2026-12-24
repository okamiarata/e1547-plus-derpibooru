import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/video.dart';

/// §955 (Okami 2026-12-24 10:27 CST Android, capturas
/// 1000120002/03: «a pesar de que twitch y picarto son
/// streaming, solo en twitch aparece la barra infinita
/// de stream»): Twitch detail is the integrated embed
/// stage carrying the shared VideoBar (§913); Picarto
/// live is pre-resolved to direct HLS (§677), so its
/// detail was the native surface with no bar at all.
/// Every direct live detail now carries the same
/// shared live bar (pause, volume, elapsed, infinite
/// line, accent LIVE badge), with no duplicated
/// «Open externally» row.
void main() {
  testWidgets('§955 shared live bar: pause, volume, elapsed, LIVE', (
    tester,
  ) async {
    final VideoService videos = fakeVideoService();
    final FakePlatformPlayer platform = FakePlatformPlayer();
    final VideoPlayer player = VideoPlayer(platformPlayer: platform);
    addTearDown(() async {
      await player.dispose();
      videos.dispose();
    });
    player.markLive();
    platform.setDuration(const Duration(seconds: 34));
    await player.seek(const Duration(seconds: 21));
    await player.play();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: videos,
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: SizedBox(
              width: 800,
              child: VideoBar(
                player: player,
                showFullscreen: false,
                showPlayPause: true,
                foregroundColor: Colors.white,
                safeArea: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
    expect(find.text('00:21'), findsOneWidget);
    expect(find.byType(LiveBadge), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    // Infinite live line: full, never seekable.
    final Slider slider = tester.widget(find.byType(Slider));
    expect(slider.value, 1.0);
    expect(slider.onChanged, isNull);
    // One fullscreen only (§834): the bar adds none.
    expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
  });

  test('§955 direct live detail carries the bar, embed keeps one row', () {
    final String post = File(
      'lib/post/widget/shared/video.dart',
    ).readAsStringSync();
    expect(post, contains('this.showLiveBar = false'));
    expect(post, contains('if (!showLiveBar || !player.isLive) return stage;'));
    expect(post, contains('showPlayPause: true'));
    // No second «Open externally» from the direct path.
    expect(post, isNot(contains("context.tr('Open externally')")));

    final String detail = File(
      'lib/post/widget/detail/image.dart',
    ).readAsStringSync();
    expect(detail, contains('PostVideoWidget(post: post, showLiveBar: true)'));
    // Outer mute hides where the bar carries volume;
    // fullscreen lifts above the bar, off the badge.
    expect(detail, contains('!(post.getVideo(context)?.isLive ?? false)'));
    expect(detail, contains('? 52'));

    final String shared = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Integrated stage (Twitch/Kick/Picarto channel…)
    // still carries the same VideoBar and exactly one
    // «Open externally» row in its detail layout.
    expect(shared, contains('showPlayPause: true'));
    expect("context.tr('Open externally')".allMatches(shared).length, 1);
    // Accent badge, shared with cards (§726).
    expect(shared, contains('LiveBadge()'));
  });
}
