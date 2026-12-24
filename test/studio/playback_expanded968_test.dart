import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §968 (Okami 2026-12-24 12:39 CST PC Bilibili
/// flechita): «el reproductor aun sigue estando encima
/// del menu y no solo en el area del contenido… el
/// video se reproduce detras del titulo y el blur no
/// esta en toda la pantalla, ademas entre la barra de
/// reproducción y la parte inferior del video hay un
/// espacio grande vacio». §947 inset only the bar;
/// the expanded route covered the rail, the blur
/// texture letterboxed, and the frame floated small.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    drawerCollapsedSwitch.value = false;
    drawerExpandedSwitch.value = false;
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  testWidgets('§968 expanded stage content-only, blur full, no gap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem item = PlaylistItem(
      title: 'Bilibili furry short',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      artist: 'creator',
      sourceHost: 'bilibili.com',
      url: 'https://www.bilibili.com/video/BV1',
      filePath: 'https://example.com/video.mp4',
      tags: ['streaming', 'video'],
    );
    PlaylistPlayback.instance.start(item, item.filePath);
    drawerCollapsedSwitch.value = true;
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
            home: PanelPlaybackShell(
              playback: PlaylistPlayback.instance,
              navigatorKey: navigatorKey,
              hasInlineMenu: true,
              child: const Scaffold(body: Text('content')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final VideoPlayer player = service.getVideo(item.filePath);
    await player.play();
    await tester.pump();

    await tester.tap(find.byTooltip('Expand'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(playbackExpanded.value, isTrue);

    final double rail = RouterDrawerRail.width;
    // Stage, title and blur start at the content edge,
    // never over the collapsed rail.
    final Finder title = find.byKey(
      const ValueKey('playback-expanded-titlebar'),
    );
    expect(tester.getTopLeft(title).dx, greaterThanOrEqualTo(rail));
    final Finder blur = find.byKey(
      const ValueKey('playback-fullscreen-blurred-fill'),
    );
    expect(
      tester
          .getTopLeft(
            find.ancestor(of: blur, matching: find.byType(FittedBox)).first,
          )
          .dx,
      greaterThanOrEqualTo(rail),
    );
    // One general blur fills the whole content stage.
    final Size blurSize = tester.getSize(
      find.ancestor(of: blur, matching: find.byType(FittedBox)).first,
    );
    expect(blurSize.width, closeTo(1280 - rail, 1));
    expect(blurSize.height, closeTo(800, 1));

    // Frame below the title, bottom touching the bar
    // reserve: no black gap, not behind the title.
    final Finder frame = find.byKey(
      const ValueKey('playback-fullscreen-video'),
    );
    expect(tester.getTopLeft(frame).dx, greaterThanOrEqualTo(rail));
    expect(
      tester.getTopLeft(frame).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(title).dy - 1),
    );
    expect(tester.getBottomLeft(frame).dy, closeTo(800 - 112, 2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§968 enrollar restores title, live bar video, arrow and X', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem item = PlaylistItem(
      title: 'Bilibili furry short',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      artist: 'creator',
      sourceHost: 'bilibili.com',
      url: 'https://www.bilibili.com/video/BV1',
      filePath: 'https://example.com/video.mp4',
      tags: ['streaming', 'video'],
    );
    PlaylistPlayback.instance.start(item, item.filePath);
    final FakePlatformPlayer fake = FakePlatformPlayer();
    final VideoService service = VideoService(
      createPlayer: () => VideoPlayer(platformPlayer: fake),
    );
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    final AnyRouteObserver observer = AnyRouteObserver();
    Widget app({required bool marker}) =>
        ChangeNotifierProvider<VideoService>.value(
          value: service,
          child: Provider<AnyRouteObserver>.value(
            value: observer,
            child: MaterialApp(
              navigatorKey: navigatorKey,
              navigatorObservers: [observer],
              home: PanelPlaybackShell(
                playback: PlaylistPlayback.instance,
                navigatorKey: navigatorKey,
                hasInlineMenu: true,
                child: marker
                    ? const PlaybackExpandedMarker(
                        child: Scaffold(body: Text('detail fullscreen')),
                      )
                    : const Scaffold(body: Text('detail')),
              ),
            ),
          ),
        );
    await tester.pumpWidget(app(marker: false));
    await tester.pump();
    final VideoPlayer barPlayer = service.getVideo(item.filePath);
    fake
      ..setDuration(const Duration(seconds: 84))
      ..setPosition(const Duration(seconds: 4));
    await barPlayer.play();
    await tester.pump();
    // Normal bar also content-only beside expanded
    // inline menu (wide, not collapsed): insets 304.
    expect(
      tester.getTopLeft(find.byType(PlaylistPlaybackBar)).dx,
      RouterDrawerRail.fullWidth,
    );

    await tester.tap(find.byTooltip('Expand'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(playbackExpanded.value, isTrue);
    // Detail fullscreen marker alive under the page:
    // both expanded surfaces registered.
    await tester.pumpWidget(app(marker: true));
    await tester.pump();
    await tester.tap(find.byTooltip('Minimize'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    // Leaving detail fullscreen too: last expanded
    // surface out restores the rolled bar.
    await tester.pumpWidget(app(marker: false));
    await tester.pump();
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(find.text(item.title), findsWidgets);
    expect(find.byTooltip('Expand'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);
    // Live video background back, not black/transparent.
    expect(find.byType(LeasedVideo), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
