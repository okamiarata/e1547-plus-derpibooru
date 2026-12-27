import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';
import '_support/video.dart';

/// §1076 (Okami 2026-12-26 11:23 CST PC, Bilibili
/// detail): «No me esta dejando oprimir la flecha del
/// reproductor, y esta descentrada, no esta a la misma
/// altura que la X». With a modal menu counted, the
/// §731 overlay carried only the X at top: 0 while the
/// flechita stayed inside the IgnorePointer bar,
/// centered in the taller title row — lower than the X
/// and dead to taps. Both ride the overlay row now,
/// same 40dp box and top; the bar hides its own copies
/// behind same-size placeholders (§852).
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
    modalMenuCount.value = 0;
  });

  const PlaylistItem item = PlaylistItem(
    title: 'Bilibili video',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'Uploader',
    sourceHost: 'bilibili.com',
    url: 'https://www.bilibili.com/video/BV1',
    filePath: 'https://example.com/video.mp4',
    tags: ['streaming', 'video'],
  );

  Future<void> pumpBar(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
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
              child: const Scaffold(body: Text('detail')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('§1076 modal counted: flechita pressable, level with X', (
    tester,
  ) async {
    await pumpBar(tester);
    // No modal: bar's own flechita + X, one center line.
    expect(find.byTooltip('Expand'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);
    expect(
      tester.getCenter(find.byTooltip('Expand')).dy,
      tester.getCenter(find.byTooltip('Close bar')).dy,
    );

    // Modal menu counted (the capture): still exactly
    // one flechita and one X painted, same height.
    modalMenuCount.value = 1;
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('Expand'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);
    expect(
      tester.getCenter(find.byTooltip('Expand')).dy,
      tester.getCenter(find.byTooltip('Close bar')).dy,
    );

    // And the flechita takes the tap: it expands.
    await tester.tap(find.byTooltip('Expand'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(playbackExpanded.value, isTrue);
    expect(tester.takeException(), isNull);
    modalMenuCount.value = 0;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  test('§1076 wiring: overlay flechita + X, placeholders in bar', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('§1076'));
    expect(playlist, contains('if (!expanded || !_expandedPageAlive)'));
    // Title row and expanded row both placeholder the
    // flechita while the overlay paints it.
    expect(
      'const SizedBox(width: 40, height: 40)'.allMatches(playlist).length,
      greaterThanOrEqualTo(2),
    );
    expect(
      'const SizedBox(width: 40, height: 48)'.allMatches(playlist).length,
      greaterThanOrEqualTo(2),
    );
  });
}
