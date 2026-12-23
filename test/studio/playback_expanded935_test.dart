import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §935 (Okami Figma 2026-12-23 10:58 CST): «Hice un
/// diseño en figma para mostrarte a como me referia que
/// quiero que sea vea cuando se abra la flechita del
/// reproductor». Expanded layout: title/author in a
/// translucent bar on top with minimize arrow + X at
/// the right, video large and contained over a
/// blurred fill of itself, playback bar at the bottom
/// with controls + timeline + LIVE (its own title row
/// hidden while expanded, no duplicate title).
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.dismissedEmbedKey = null;
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  testWidgets('§935 expanded Figma layout, X on top closes', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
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
