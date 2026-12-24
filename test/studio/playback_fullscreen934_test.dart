import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §934 (Okami 2026-12-23 10:45 CST, PC, live integrado
/// kanashiipanda): «La pantalla completa de los que
/// estan integrados se ve asi y no deja cerrar la barra
/// de reproducción. Si se oprime la flechita del
/// reproductor el video sale cortado». Two causes: the
/// §711 bar dismissal only covered embeds, so the X on
/// native integrated playback cleared the session and
/// the detail/fullscreen frame re-registered the same
/// player, resurrecting the bar; and the bar's
/// fullscreen page filled the area with BoxFit.cover
/// (§665), cropping the frame instead of the contained
/// §834 stage.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.dismissedEmbedKey = null;
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  PlaylistItem live() => const PlaylistItem(
    title: 'kanashiipanda — Book of Lust Stream',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'kanashiipanda',
    sourceHost: 'picarto.tv',
    url: 'https://picarto.tv/kanashiipanda',
    filePath: 'https://stream.picarto.tv/live/kanashiipanda.m3u8',
    tags: ['streaming', 'video', 'live'],
  );

  test('§934 dismissed native live is not re-adopted', () {
    final PlaylistItem item = live();
    final String key = item.filePath;
    PlaylistPlayback.instance.start(item, key);
    // The bar X: user stop, native (not an embed URL).
    PlaylistPlayback.instance.clear(userStopped: true);
    expect(PlaylistPlayback.instance.item, isNull);
    expect(PlaylistPlayback.instance.dismissedEmbedKey, key);
    // Detail/fullscreen frame re-registering on rebuild
    // must not resurrect the bar.
    registerGalleryMediaPlayback(
      playlistItemPost(item),
      playerKey: key,
      host: 'picarto.tv',
    );
    expect(PlaylistPlayback.instance.item, isNull);
    // Leaving the detail forgets the dismissal; reopening
    // adopts again. Explicit play also clears it.
    PlaylistPlayback.instance.forgetDismissedEmbed(key);
    // §946: leaving the detail also forgets the page
    // identity (dispose forgets sources too).
    PlaylistPlayback.instance.forgetDismissedEmbed(item.url);
    registerGalleryMediaPlayback(
      playlistItemPost(item),
      playerKey: key,
      host: 'picarto.tv',
    );
    expect(PlaylistPlayback.instance.item, isNotNull);
    PlaylistPlayback.instance.clear(userStopped: true);
    PlaylistPlayback.instance.start(item, key);
    expect(PlaylistPlayback.instance.dismissedEmbedKey, isNull);
    expect(PlaylistPlayback.instance.item, isNotNull);
  });

  testWidgets('§934 fullscreen contained, arrow minimizes, X closes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PlaylistItem item = live();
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

    // Flechita: expand to the app fullscreen, contained.
    await tester.tap(find.byTooltip('Expand'));
    // §935: minimize/X now live in the top title bar;
    // let the slide-up transition land before tapping.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(playbackExpanded.value, isTrue);
    final Finder videoFinder = find.byKey(
      const ValueKey('playback-fullscreen-video'),
    );
    expect(videoFinder, findsOneWidget);
    final LeasedVideo leased = tester.widget<LeasedVideo>(videoFinder);
    expect(leased.fit, BoxFit.contain);
    // The arrow already points down (minimize), never a
    // second expand stacked over the first.
    expect(find.byTooltip('Minimize'), findsOneWidget);
    expect(find.byTooltip('Expand'), findsNothing);

    // Minimize returns without stopping playback.
    await tester.tap(find.byTooltip('Minimize'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(player.state.playing, isTrue);
    expect(find.text('streaming detail'), findsOneWidget);

    // X closes the bar for real and it stays closed.
    await tester.tap(find.byTooltip('Close bar'));
    await tester.pump();
    await tester.pump();
    expect(PlaylistPlayback.instance.item, isNull);
    expect(find.byTooltip('Close bar'), findsNothing);
    registerGalleryMediaPlayback(
      playlistItemPost(item),
      playerKey: item.filePath,
      host: 'picarto.tv',
    );
    await tester.pump();
    expect(PlaylistPlayback.instance.item, isNull);
    expect(find.byTooltip('Close bar'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
