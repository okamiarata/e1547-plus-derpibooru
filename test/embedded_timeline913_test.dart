import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/video.dart';

/// §913 (Okami 2026-12-22 00:56 CST probando §901
/// desktop, Picarto integrado): «Los videos embeded
/// tienen un problema, no tienen linea de
/// reproducciòn». Cause in code: the desktop
/// integrated stage (§895) painted the native stream
/// with `controls: null` and tap-to-pause only — no
/// timeline, no times, no seek on any integrated
/// source (Picarto live/recordings, Bilibili,
/// HentaiLa, AniPM, Twitch, Kick, Vimeo,
/// Dailymotion), in detail, fullscreen, playlist
/// and media viewer alike. The shared VideoBar
/// existed but lived in post/widget/shared,
/// unreachable from the shared embed player. It now
/// lives in shared/widget/video.dart and the
/// integrated stage carries it below the video area
/// (never overlaying subtitles, §904): VODs seek,
/// live shows elapsed + LIVE (§438).
void main() {
  Widget stage(VideoService videos, VideoPlayer player) =>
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
      );

  testWidgets('§913 VOD timeline shows times and seeks', (tester) async {
    final VideoService videos = fakeVideoService();
    final FakePlatformPlayer platform = FakePlatformPlayer();
    final VideoPlayer player = VideoPlayer(platformPlayer: platform);
    addTearDown(() async {
      await player.dispose();
      videos.dispose();
    });
    platform.setDuration(const Duration(minutes: 10));
    await player.seek(const Duration(minutes: 1));

    await tester.pumpWidget(stage(videos, player));
    await tester.pump();

    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('01:00'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    // One fullscreen only (§834): no fullscreen
    // button of the bar's own in the embed stage.
    expect(find.byIcon(Icons.fullscreen_exit), findsNothing);

    await tester.drag(find.byType(Slider), const Offset(200, 0));
    await tester.pump();
    expect(player.state.position, greaterThan(const Duration(minutes: 1)));
  });

  testWidgets('§913 play/pause in the timeline drives the player', (
    tester,
  ) async {
    final VideoService videos = fakeVideoService();
    final FakePlatformPlayer platform = FakePlatformPlayer();
    final VideoPlayer player = VideoPlayer(platformPlayer: platform);
    addTearDown(() async {
      await player.dispose();
      videos.dispose();
    });
    platform.setDuration(const Duration(minutes: 10));

    await tester.pumpWidget(stage(videos, player));
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(player.state.playing, isTrue);
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(player.state.playing, isFalse);
  });

  testWidgets('§913 live shows elapsed and LIVE, never seeks', (tester) async {
    final VideoService videos = fakeVideoService();
    final FakePlatformPlayer platform = FakePlatformPlayer();
    final VideoPlayer player = VideoPlayer(platformPlayer: platform);
    addTearDown(() async {
      await player.dispose();
      videos.dispose();
    });
    player.markLive();
    platform.setDuration(const Duration(seconds: 34));
    await player.seek(const Duration(minutes: 3));

    await tester.pumpWidget(stage(videos, player));
    await tester.pump();

    expect(find.text('03:00'), findsOneWidget);
    expect(find.byType(LiveBadge), findsOneWidget);
    final Slider slider = tester.widget(find.byType(Slider));
    expect(slider.onChanged, isNull);
  });

  test('§913 integrated stage carries the shared timeline', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // One VideoBar definition, in shared; the post
    // copy is gone so the bars cannot drift.
    expect('class VideoBar'.allMatches(video).length, 1);
    final String post = File(
      'lib/post/widget/shared/video.dart',
    ).readAsStringSync();
    expect(post, isNot(contains('class VideoBar')));
    // The desktop integrated stage paints it below
    // the video (Column + Expanded stage), with
    // play/pause and white foreground on black.
    expect(video, contains('showPlayPause: true'));
    expect(video, contains('foregroundColor: Colors.white'));
    // Mobile WebView / §852 window keep the site
    // player's own timeline: no second bar there,
    // and the native surface still carries no
    // media_kit controls of its own (§834).
    expect(video, contains('LeasedVideo(player: player, controls: null)'));
    expect('VideoBar('.allMatches(video).length, 2);
  });
}
