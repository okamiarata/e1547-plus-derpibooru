import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';
import '_support/video.dart';

/// §1058 (Okami 2026-12-25 22:25 CST Android, Hanime
/// detail): «Se perdio el boton de cerrar y el de
/// flechita» — the bar sat in expanded layout
/// (controls + timeline, no title row) with neither
/// button anywhere. Only the §935 Figma page carries
/// minimize + X in its title bar; the detail
/// fullscreen marker and a stranded expanded flag
/// must never lose them.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  const PlaylistItem item = PlaylistItem(
    title: 'Hanime episode',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'White Bear',
    sourceHost: 'hanime.tv',
    url: 'https://hanime.tv/videos/hentai/episode',
    filePath: 'https://example.com/video.mp4',
    tags: ['streaming', 'video'],
  );

  Future<void> pumpBar(WidgetTester tester, {required bool marker}) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
              child: marker
                  ? const PlaybackExpandedMarker(
                      child: Scaffold(body: Text('detail fullscreen')),
                    )
                  : const Scaffold(body: Text('detail')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('§1058 marker expanded bar keeps flechita and X', (tester) async {
    await pumpBar(tester, marker: true);
    expect(playbackExpanded.value, isTrue);
    // No Figma title bar on this surface: the bar
    // itself carries both buttons.
    expect(find.byTooltip('Minimize'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);
    await tester.tap(find.byTooltip('Minimize'));
    await tester.pump();
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(find.byTooltip('Expand'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§1058 stranded expanded flag self-heals to collapsed bar', (
    tester,
  ) async {
    await pumpBar(tester, marker: false);
    expect(find.byTooltip('Expand'), findsOneWidget);
    // Owner gone, flag left behind (the capture).
    playbackExpanded.value = true;
    await tester.pump();
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(find.text(item.title), findsWidgets);
    expect(find.byTooltip('Expand'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  test('§1058 wiring: token owners, bar buttons, self-heal', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('class _ExpandedSurface'));
    expect(playlist, contains('minimizePlaybackExpanded'));
    expect(playlist, contains('expandedBarButtons'));
    expect(playlist, contains('_expandedSurfaces.isEmpty'));
    expect(playlist, isNot(contains('_expandedSurfaceCount')));
  });
}
