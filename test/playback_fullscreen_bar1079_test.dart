import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';
import '_support/video.dart';

/// §1079 (Okami 2026-12-26 11:40 CST PC, Anikoto):
/// «la barra de reproducción se bugeo, se encima en
/// la pantalla completa… cuando se bugea se muestra
/// con un blur separado y el titulo no sale arriba
/// y no deja cerrarla». Detail fullscreen expanded
/// the bar (controls + timeline, no title row) but
/// its app bar carried only back + options: title
/// nowhere, chevron/X stranded in the controls row
/// (§1058), scaffold band under the stage blur.
/// Now the frame carries the Figma title bar (§935)
/// and one blur behind the transparent bar.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  const PlaylistItem item = PlaylistItem(
    title: 'Episode 9 — Episode 9',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'Anikoto',
    sourceHost: 'anikoto.cz',
    url: 'https://anikoto.cz/watch/episode-9',
    filePath: 'https://example.com/video.mp4',
    tags: ['streaming', 'video'],
  );

  testWidgets('§1079 title-bar frame: bar has no duplicate chevron/X', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PlaylistPlayback.instance.start(item, item.filePath);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    final AnyRouteObserver observer = AnyRouteObserver();
    await tester.pumpWidget(
      ChangeNotifierProvider<VideoService>.value(
        value: fakeVideoService(),
        child: Provider<AnyRouteObserver>.value(
          value: observer,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            navigatorObservers: [observer],
            home: PanelPlaybackShell(
              playback: PlaylistPlayback.instance,
              navigatorKey: navigatorKey,
              child: const PlaybackExpandedMarker(
                carriesTitleBar: true,
                child: Scaffold(body: Text('detail fullscreen')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(playbackExpanded.value, isTrue);
    // Title/minimize/X live in the frame app bar;
    // the bar below is controls + timeline only.
    expect(find.byTooltip('Minimize'), findsNothing);
    expect(find.byTooltip('Close bar'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  test('§1079 wiring: title top, close X, one blur behind bar', () {
    final String appbar = File(
      'lib/post/widget/fullscreen/appbar.dart',
    ).readAsStringSync();
    expect(appbar, contains('§1079'));
    expect(appbar, contains('cleanMediaSessionTitle'));
    expect(appbar, contains("context.tr('Close bar')"));
    expect(appbar, contains('userStopped: true'));
    final String frame = File(
      'lib/post/widget/fullscreen/frame.dart',
    ).readAsStringSync();
    expect(frame, contains('carriesTitleBar:'));
    expect(frame, contains('ImageFilter.blur'));
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('carriesTitleBar'));
    expect(playlist, contains('isPage: widget.carriesTitleBar'));
    // §1079 inactivity: hidden interface lifts the
    // frame reserve so the video grows into the
    // bar's space (integrated + WebView fallback).
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('widget.fill && hidden == 0'));
    expect(video, contains('showIntegrated || hidden > 0'));
    expect('AnimatedPadding'.allMatches(video).length, greaterThanOrEqualTo(2));
  });
}
