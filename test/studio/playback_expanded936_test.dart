import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §936 (Okami 2026-12-23 11:36 CST: «Si pero hay que
/// adaptar algo similar en android también»): the
/// §935 Figma expanded layout on a phone — portrait
/// and landscape, status/gesture insets reserved,
/// first tap with the interface auto-hidden reveals
/// it without pausing, lighter blur on narrow
/// screens, no overflow, no duplicate title.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.dismissedEmbedKey = null;
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  testWidgets('§936 Android expanded layout portrait+landscape', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 24);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem item = PlaylistItem(
      title: 'kanashiipanda — Book of Lust Stream',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      artist: 'kanashiipanda',
      sourceHost: 'picarto.tv',
      url: 'https://picarto.tv/kanashiipanda',
      filePath: 'https://stream.picarto.tv/live/kanashiipanda.m3u8',
      tags: ['streaming', 'video', 'live'],
    );
    PlaylistPlayback.instance.start(item, item.filePath);
    final VideoService service = fakeVideoService();
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    final AnyRouteObserver observer = AnyRouteObserver();
    await tester.pumpWidget(
      ChangeNotifierProvider<VideoService>.value(
        value: service,
        child: Provider<AnyRouteObserver>.value(
          value: observer,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            navigatorObservers: [observer],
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
            home: const Scaffold(body: Text('streaming detail')),
          ),
        ),
      ),
    );
    await tester.pump();
    final VideoPlayer player = service.getVideo(item.filePath, live: true);
    await player.play();
    await tester.pump();

    await tester.tap(find.byTooltip('Expand'));
    // Slide-up transition (320 ms) needs frames to land.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(playbackExpanded.value, isTrue);
    // Title bar on top, title/author exactly once.
    expect(
      find.byKey(const ValueKey('playback-expanded-titlebar')),
      findsOneWidget,
    );
    expect(find.text(item.title), findsOneWidget);
    expect(find.text('kanashiipanda'), findsOneWidget);
    // Video contained over blurred fill of itself.
    final LeasedVideo main = tester.widget<LeasedVideo>(
      find.byKey(const ValueKey('playback-fullscreen-video')),
    );
    expect(main.fit, BoxFit.contain);
    final LeasedVideo fill = tester.widget<LeasedVideo>(
      find.byKey(const ValueKey('playback-fullscreen-blurred-fill')),
    );
    expect(fill.fit, BoxFit.cover);
    expect(find.byType(ImageFiltered), findsOneWidget);
    // Bottom bar: controls + LIVE, one minimize, one X.
    expect(find.byTooltip('Minimize'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    // Title bar sits above the video stage.
    final double titleBottom = tester
        .getBottomLeft(find.byKey(const ValueKey('playback-expanded-titlebar')))
        .dy;
    final double videoTop = tester
        .getTopLeft(find.byKey(const ValueKey('playback-fullscreen-video')))
        .dy;
    expect(titleBottom, lessThanOrEqualTo(videoTop + 1));

    // §936: reserve includes the gesture inset, so the
    // stage ends where the real bar begins.
    final double videoBottom = tester
        .getBottomLeft(find.byKey(const ValueKey('playback-fullscreen-video')))
        .dy;
    expect(videoBottom, lessThanOrEqualTo(844 - 112 - 24 + 1));
    // Rotate to landscape with a side notch inset.
    tester.view.physicalSize = const Size(844, 390);
    tester.view.padding = const FakeViewPadding(left: 47, bottom: 21);
    tester.view.viewPadding = const FakeViewPadding(left: 47, bottom: 21);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('playback-expanded-titlebar')),
      findsOneWidget,
    );
    expect(find.text('LIVE'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Interface auto-hides while playing; first tap
    // reveals it without pausing (§936 Android).
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('playback-expanded-titlebar')),
      findsNothing,
    );
    await tester.tapAt(const Offset(422, 180));
    await tester.pump();
    expect(player.state.playing, isTrue);
    expect(
      find.byKey(const ValueKey('playback-expanded-titlebar')),
      findsOneWidget,
    );

    // X on top closes for real and leaves fullscreen.
    await tester.tap(find.byTooltip('Close bar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(PlaylistPlayback.instance.item, isNull);
    expect(playbackExpanded.value, isFalse);
    expect(find.text('streaming detail'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
