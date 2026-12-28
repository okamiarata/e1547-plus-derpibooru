import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';
import '_support/video.dart';

/// §1125 (Okami 2026-12-28 01:58 CST phone, HentaiLa,
/// after build §1120–§1124): «Sigue bugeandose la
/// barra de reproduccion, ahora al cerrarse se pone
/// transparente y desaparecio la flecha y la cruz».
/// Expanded page carried title/flecha/X; enrolling
/// back to the detail left the bar transparent over
/// Sources with controls only — no title, no flecha,
/// no X. §1124's route-currency token did not hold
/// on device, so this is a real widget cycle:
/// detail -> flecha arriba -> flecha abajo -> the
/// collapsed bar must be back whole.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  const PlaylistItem item = PlaylistItem(
    title: 'HentaiLa episode',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'HentaiLa',
    sourceHost: 'hentaila.com',
    url: 'https://hentaila.com/media/episode/1',
    filePath: 'https://example.com/video.mp4',
    tags: ['streaming', 'video'],
  );

  Future<void> pumpDetail(WidgetTester tester) async {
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
              child: const Scaffold(body: Text('detail Sources')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('§1125 expand then enroll restores collapsed bar', (
    tester,
  ) async {
    await pumpDetail(tester);
    expect(find.byTooltip('Expand'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);

    await tester.tap(find.byTooltip('Expand'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(playbackExpanded.value, isTrue);
    expect(
      find.byKey(const ValueKey('playback-expanded-titlebar')),
      findsOneWidget,
    );
    expect(find.byTooltip('Minimize'), findsOneWidget);

    await tester.tap(find.byTooltip('Minimize'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();

    // Collapsed bar whole again: title, flecha arriba
    // and X visible over the detail, never the
    // transparent controls-only expanded layout.
    expect(playbackExpanded.value, isFalse);
    expect(find.text('detail Sources'), findsOneWidget);
    expect(find.text(item.title), findsWidgets);
    expect(find.byTooltip('Expand'), findsOneWidget);
    expect(find.byTooltip('Close bar'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
