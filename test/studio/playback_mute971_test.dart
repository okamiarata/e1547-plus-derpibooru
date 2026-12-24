import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §971 (Okami 2026-12-24 13:48 CST Anikoto PC
/// integrado 02:46/23:17): «Anikoto ya se reproduce
/// bien integrado, pero el boton de mute no
/// funciona, sigue sonando aunque ponga mute. Y la
/// barra de reproducción aun se encima en el menu,
/// solo la imagen de la barra de reproducción se
/// encaja correctamente dentro del contenido».
/// The integrated native player lived outside the
/// VideoService pool, so the detail/expanded
/// VideoBar global mute never reached it; and the
/// shell reserve padded the whole child, menu
/// included, so the rail ended where the bar began.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    debugClearIntegratedPlayers();
    drawerCollapsedSwitch.value = false;
    drawerExpandedSwitch.value = false;
    playbackExpanded.value = false;
    playbackBarHeight.value = 0;
  });

  test('§971 mute detalle/barra/expandido silencia el integrado', () async {
    const String url = 'https://anikoto.cz/watch/show/ep-1';
    final FakePlatformPlayer fake = FakePlatformPlayer();
    debugRegisterIntegratedPlayer(url, VideoPlayer(platformPlayer: fake));
    final VideoService service = VideoService();

    // Detail/expanded VideoBar global mute reaches
    // the integrated player outside the pool.
    service.muteVideos = true;
    await Future<void>.delayed(Duration.zero);
    expect(fake.volume, 0);

    // Bar embed mute is its own flag: unmuting the
    // global surface never unmutes the bar's.
    setIntegratedPlayerMuted(url, embed: true);
    service.muteVideos = false;
    await Future<void>.delayed(Duration.zero);
    expect(fake.volume, 0);
    setIntegratedPlayerMuted(url, embed: false);
    await Future<void>.delayed(Duration.zero);
    expect(fake.volume, 100);

    // The bar session toggle drives it directly.
    const PlaylistItem item = PlaylistItem(
      title: 'Episode 1',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      artist: 'Anikoto',
      sourceHost: 'anikoto.cz',
      url: url,
      tags: ['streaming', 'video'],
    );
    PlaylistPlayback.instance.start(item, url);
    PlaylistPlayback.instance.toggleEmbedMuted();
    await Future<void>.delayed(Duration.zero);
    expect(fake.volume, 0);
    PlaylistPlayback.instance.toggleEmbedMuted();
    await Future<void>.delayed(Duration.zero);
    expect(fake.volume, 100);
  });

  testWidgets('§971 barra solo en contenido, menú a toda altura', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;
    const PlaylistItem item = PlaylistItem(
      title: 'Episode 1',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      artist: 'Anikoto',
      sourceHost: 'anikoto.cz',
      url: 'https://anikoto.cz/watch/show/ep-1',
      filePath: 'https://example.com/video.mp4',
      tags: ['streaming', 'video'],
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
            home: NavigationProvider(
              destinations: [
                NamedRouterDrawerDestination(
                  name: 'Home',
                  icon: const Icon(Icons.home),
                  path: '/',
                  builder: (_) => const Scaffold(body: Text('home page')),
                ),
                NamedRouterDrawerDestination(
                  name: 'Search',
                  icon: const Icon(Icons.search),
                  path: '/search',
                  builder: (_) => const Scaffold(body: Text('search page')),
                ),
              ],
              child: PanelPlaybackShell(
                playback: PlaylistPlayback.instance,
                navigatorKey: navigatorKey,
                hasInlineMenu: true,
                child: RouterDrawerMenuLayout(
                  navigatorKey: navigatorKey,
                  child: const Scaffold(
                    key: Key('content'),
                    body: Center(child: Text('content')),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    const double rail = RouterDrawerRail.width;
    // Whole bar (not only its image) starts at the
    // content edge, never over the rail.
    final Rect bar = tester.getRect(find.byType(PlaylistPlaybackBar));
    expect(bar.left, greaterThanOrEqualTo(rail));
    expect(bar.bottom, closeTo(800, 1));
    // Reserve pads the content only: content ends
    // above the bar, menu layout keeps full height.
    final Rect content = tester.getRect(find.byKey(const Key('content')));
    expect(content.left, greaterThanOrEqualTo(rail));
    expect(content.bottom, closeTo(bar.top, 2));
    expect(
      tester.getSize(find.byType(RouterDrawerMenuLayout)).height,
      closeTo(800, 1),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
