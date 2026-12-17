import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/video.dart';

/// §603: fullscreen song/video shows the shared
/// playback-bar design as bottom overlay; hiding the
/// fullscreen interface hides the bar too (like the
/// menu), tap shows it again. §604: sign-in check rests
/// above the playback bar, body ends above it.
void main() {
  tearDown(() {
    PlaylistPlayback.instance.clear();
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  testWidgets('§603 bar hides with fullscreen interface', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem video = PlaylistItem(
      id: 603,
      title: 'Juno helps Maxx fix his order',
      artist: 'junoandmaxx',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.link,
      url: 'https://example.net/juno-maxx.mp4',
    );
    PlaylistPlayback.instance.start(video, video.playableUrl);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChangeNotifierProvider<VideoService>.value(
              value: fakeVideoService(),
              child: const PlaylistPlaybackBar(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.byType(Slider), findsWidgets);

    fullscreenMenuHiddenCount.value = 1;
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow), findsNothing);

    fullscreenMenuHiddenCount.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§603 fullscreen audio has no own seek row', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider<VideoService>.value(
            value: fakeVideoService(),
            child: const MediaAudioPlayer(
              url: 'https://example.net/song.mp3',
              showBar: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(VideoBar), findsNothing);
    expect(find.byType(Slider), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§604 check button and body rest above the bar', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    playbackBarHeight.value = 194;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlaybackBodyPadding(child: SizedBox.expand()),
          floatingActionButton: PlaybackFabPadding(
            child: FloatingActionButton(
              onPressed: null,
              child: Icon(Icons.check),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // FAB bottom sits above the 194dp bar top.
    final double fabBottom = tester
        .getBottomLeft(find.byType(FloatingActionButton))
        .dy;
    expect(fabBottom, lessThanOrEqualTo(844 - 194));
    expect(tester.takeException(), isNull);
  });
}
