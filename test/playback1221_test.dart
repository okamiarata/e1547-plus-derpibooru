import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';
import '_support/video.dart';

/// §1221 (Okami 2026-12-30 14:09 CST PC, Anikoto,
/// build §1162–§1189): «El reproductor sigue
/// bugeandose despues de cerrar la flechita, al
/// momento de cerrarla desaparece el titulo, la
/// flecha y la x, y deja de sincronizarse el video
/// con la barra, el fallo siempre es al cerrar el
/// reproductor con la flechita». Enroll is final:
/// the minimized owner is dead and never resurrects
/// into the black expanded bar; a bar follows only
/// owners of its exact navigator; enroll pulses the
/// integrated registry and the bar VideoBar is keyed
/// by the sounding player instance.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  const PlaylistItem item = PlaylistItem(
    title: 'Anikoto episode 6',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'Anikoto',
    sourceHost: 'anikoto.cz',
    url: 'https://anikoto.cz/watch/episode/6',
    filePath: 'https://example.com/video.mp4',
    tags: ['streaming', 'video'],
  );

  test('§1221 minimized owner dead, exact navigator, resync pulse', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(playlist, contains('bool dead = false;'));
    expect(playlist, contains('if (surface.dead) return;'));
    expect(playlist, contains('_retireExpandedSurface(widget.surface);'));
    expect(playlist, contains('_retireExpandedSurface(_surface);'));
    expect(
      playlist,
      contains('barNavigator == null || identical(navigator, barNavigator)'),
    );
    expect(
      playlist,
      isNot(contains('navigator == null ||\n          identical')),
    );
    expect(playlist, contains('notifyIntegratedPlayersChanged();'));
    expect(playlist, contains('key: ObjectKey(player),'));
    expect(video, contains('void notifyIntegratedPlayersChanged()'));
    // Log amendment: marker reclaim suppressed + owner
    // log line + VideoBar clock reset on player change.
    expect(playlist, contains('suppressedAfterEnroll'));
    expect(playlist, contains('_detailMarkerSurfaces'));
    expect(playlist, contains("Logger('PlaybackExpand')"));
    expect(playlist, contains('PlaybackExpand leg action='));
    expect(video, contains('seeking = false;'));
  });

  testWidgets('§1221 expand/enroll twice restores collapsed bar PC', (
    tester,
  ) async {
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
              hasInlineMenu: true,
              child: const Scaffold(body: Text('Anikoto detail')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    for (int cycle = 0; cycle < 2; cycle++) {
      expect(find.byTooltip('Expand'), findsOneWidget);
      expect(find.byTooltip('Close bar'), findsOneWidget);
      await tester.tap(find.byTooltip('Expand'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(playbackExpanded.value, isTrue);
      expect(find.byTooltip('Minimize'), findsOneWidget);

      await tester.tap(find.byTooltip('Minimize'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();

      // Collapsed whole every time: title, flechita
      // up and X, never black expanded controls only.
      expect(playbackExpanded.value, isFalse);
      expect(find.text('Anikoto detail'), findsOneWidget);
      expect(find.text(item.title), findsWidgets);
      expect(find.byTooltip('Expand'), findsOneWidget);
      expect(find.byTooltip('Close bar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
