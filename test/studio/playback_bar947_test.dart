import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §947 (Okami 2026-12-24 04:05 CST): «habra manera de
/// hacer que la barra de reproducción sea parte solo de
/// el contenido y que no se encime al menu colapsado?»
/// The panel shell wraps the menu layout, so the bar
/// spanned the whole panel including under the rail.
/// Panels carrying the inline menu now inset the bar by
/// the rail; no rail = full width as before.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    drawerCollapsedSwitch.value = false;
    drawerExpandedSwitch.value = false;
    playbackExpanded.value = false;
    playbackBarHeight.value = 0;
  });

  const PlaylistItem item = PlaylistItem(
    title: 'didoh44078 — My Channel Title',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'didoh44078',
    sourceHost: 'picarto.tv',
    url: 'https://picarto.tv/didoh44078',
    filePath: 'https://stream.picarto.tv/live/a.m3u8',
    tags: ['streaming', 'video', 'live'],
  );

  Future<void> pumpShell(
    WidgetTester tester, {
    required bool hasInlineMenu,
  }) async {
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
            home: PanelPlaybackShell(
              playback: PlaylistPlayback.instance,
              navigatorKey: navigatorKey,
              hasInlineMenu: hasInlineMenu,
              child: const Scaffold(body: Text('content')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  double barLeft(WidgetTester tester) =>
      tester.getTopLeft(find.byType(PlaylistPlaybackBar)).dx;

  testWidgets('§947 bar insets by the rail only with inline menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Collapsed rail on desktop: bar starts at the rail
    // edge (80), content area only.
    drawerCollapsedSwitch.value = true;
    await pumpShell(tester, hasInlineMenu: true);
    expect(barLeft(tester), RouterDrawerRail.width);

    // §968 supersedes: not collapsed on a wide window
    // the expanded inline drawer is beside the
    // content, so the normal bar insets by its width
    // too — never over the menu in either form.
    drawerCollapsedSwitch.value = false;
    await tester.pump();
    expect(barLeft(tester), RouterDrawerRail.fullWidth);

    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§947 split secondary panel never insets', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;
    await pumpShell(tester, hasInlineMenu: false);
    expect(barLeft(tester), 0);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§947 compact rail insets by the compact width', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;
    await pumpShell(tester, hasInlineMenu: true);
    expect(barLeft(tester), RouterDrawerRail.compactWidth);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });
}
