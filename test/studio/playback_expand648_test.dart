import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §648: the bar rides in MaterialApp.builder, above the
/// Navigator and outside MenuNavigatorScope; the expand
/// arrow did nothing on the phone. The shell now passes
/// its NavigatorState explicitly.
void main() {
  setUpAll(() async => initializeTestApp());
  tearDown(() {
    PlaylistPlayback.instance.clear();
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
  });

  testWidgets('§648 arrow expands/minimizes from shell placement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem video = PlaylistItem(
      id: 648,
      title: 'Juno becomes an AIM-9',
      artist: 'junoandmaxx',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/video/aim9.mp4',
    );
    PlaylistPlayback.instance.start(video, video.playableUrl);
    final VideoService service = fakeVideoService();
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<VideoService>.value(
        value: service,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          // Real shell placement: bar in builder, above the
          // Navigator, no MenuNavigatorScope ancestor.
          builder: (context, child) => Stack(
            children: [
              child!,
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: PlaylistPlaybackBar(navigatorKey: navigatorKey),
              ),
            ],
          ),
          home: const Scaffold(body: Text('artist page')),
        ),
      ),
    );
    await tester.pump();
    final VideoPlayer player = service.getVideo(video.playableUrl);
    await player.play();
    await tester.pump();

    await tester.tap(find.byTooltip('Expand'));
    await tester.pump(const Duration(seconds: 1));
    expect(playbackExpanded.value, isTrue);
    expect(player.state.playing, isTrue);
    await tester.pump();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);

    // Tap media pauses, tap again resumes, same player.
    await tester.tapAt(const Offset(195, 200));
    await tester.pump(const Duration(milliseconds: 800));
    expect(player.state.playing, isFalse);
    await tester.tapAt(const Offset(195, 200));
    await tester.pump(const Duration(milliseconds: 800));
    expect(player.state.playing, isTrue);

    // Arrow down minimizes without stopping playback.
    await tester.tap(find.byTooltip('Minimize'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(player.state.playing, isTrue);
    expect(find.text('artist page'), findsOneWidget);

    // Expand again, drag down on media minimizes.
    await tester.tap(find.byTooltip('Expand'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(playbackExpanded.value, isTrue);
    await tester.dragFrom(const Offset(195, 200), const Offset(0, 220));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(player.state.playing, isTrue);
    // Like reacts locally; unsupported remote hides heart.
    await tester.tap(find.byTooltip('Add to favourites'));
    await tester.pump();
    expect(PlaylistPlayback.instance.item?.liked, isTrue);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  test('§648 title strips [/quote] BBCode', () {
    expect(cleanMediaSessionTitle('[/quote] taxes'), 'taxes');
    expect(
      manualTitleFromDescription(
        '[/quote] taxes',
        host: 'e621.net',
        postId: 1,
      ),
      'taxes',
    );
  });
}
