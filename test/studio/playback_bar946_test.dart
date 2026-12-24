import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §946 (Okami 2026-12-24 04:03 CST, PC): «la barra
/// de reproducción se trabo de nuevo, no me deja
/// cerrarla, fue al reproducir un video de picarto y
/// usar la funcion de la flechita». Bar LIVE over an
/// Anikoto detail, X visible, not closing. §934's
/// dismissal was one exact stream key in one
/// session; panels/tabs own separate sessions (§653)
/// and a live key can rotate on reload, so adoption
/// resurrected the bar. Dismissal is now shared by
/// item identity and the X clears sibling sessions.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.dismissedEmbedKey = null;
    PlaylistPlayback.instance.forgetDismissedEmbed(
      'https://picarto.tv/didoh44078',
    );
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  PlaylistItem live(String key) => PlaylistItem(
    title: 'didoh44078 — My Channel Title',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'didoh44078',
    sourceHost: 'picarto.tv',
    url: 'https://picarto.tv/didoh44078',
    filePath: key,
    tags: const ['streaming', 'video', 'live'],
  );

  test('§946 rotated key and sibling session stay closed', () {
    const String key1 = 'https://stream.picarto.tv/live/a.m3u8?token=1';
    const String key2 = 'https://stream.picarto.tv/live/b.m3u8?token=2';
    final PlaylistPlayback sibling = PlaylistPlayback();
    addTearDown(sibling.dispose);
    PlaylistPlayback.instance.start(live(key1), key1);
    sibling.start(live(key2), key2);

    // The X on the visible bar.
    PlaylistPlayback.instance.clear(userStopped: true);
    expect(PlaylistPlayback.instance.item, isNull);
    // Sibling panel/tab session holding the same live
    // closed too — no bar survives the X.
    expect(sibling.item, isNull);

    // Detail re-adopting under the rotated key, same
    // page identity in sources: no resurrection.
    registerGalleryMediaPlayback(
      playlistItemPost(live(key2)),
      playerKey: key2,
      host: 'picarto.tv',
    );
    expect(PlaylistPlayback.instance.item, isNull);

    // Explicit play forgets the dismissal.
    PlaylistPlayback.instance.start(live(key2), key2);
    expect(PlaylistPlayback.instance.item, isNotNull);
    PlaylistPlayback.instance.clear(userStopped: true);
    // Leaving the detail forgets by page identity.
    PlaylistPlayback.instance.forgetDismissedEmbed(
      'https://picarto.tv/didoh44078',
    );
    PlaylistPlayback.instance.forgetDismissedEmbed(key2);
    registerGalleryMediaPlayback(
      playlistItemPost(live(key2)),
      playerKey: key2,
      host: 'picarto.tv',
    );
    expect(PlaylistPlayback.instance.item, isNotNull);
  });

  test('§946 opening another source replaces the previous', () {
    const String picarto = 'https://stream.picarto.tv/live/a.m3u8';
    const String anikoto = 'https://cdn.example/ep1.m3u8';
    final PlaylistPlayback sibling = PlaylistPlayback();
    addTearDown(sibling.dispose);
    sibling.start(live(picarto), picarto);
    expect(sibling.item, isNotNull);
    // Anikoto opens in another session: Picarto stops
    // and its bar identity is gone, one item app-wide.
    PlaylistPlayback.instance.start(
      const PlaylistItem(
        title: 'Episode 1 — Episode 1',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.streaming,
        artist: 'Anikoto',
        sourceHost: 'anikoto.cz',
        url: 'https://anikoto.cz/watch/x/ep-1',
        filePath: anikoto,
        tags: ['streaming', 'video'],
      ),
      anikoto,
    );
    expect(sibling.item, isNull);
    expect(PlaylistPlayback.instance.item!.artist, 'Anikoto');
    // X closes the only session there is.
    PlaylistPlayback.instance.clear(userStopped: true);
    expect(PlaylistPlayback.instance.item, isNull);
    expect(sibling.item, isNull);
  });

  testWidgets('§946 expand, minimize, X closes and stays', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const String key = 'https://stream.picarto.tv/live/a.m3u8';
    final PlaylistItem item = live(key);
    PlaylistPlayback.instance.start(item, key);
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
            home: const Scaffold(body: Text('anikoto detail')),
          ),
        ),
      ),
    );
    await tester.pump();
    final VideoPlayer player = service.getVideo(key, live: true);
    await player.play();
    await tester.pump();

    // Flechita expand, then minimize: playback keeps.
    await tester.tap(find.byTooltip('Expand'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(playbackExpanded.value, isTrue);
    await tester.tap(find.byTooltip('Minimize'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(player.state.playing, isTrue);

    // X closes for real, stops, and adoption under a
    // rotated key does not resurrect it.
    await tester.tap(find.byTooltip('Close bar'));
    await tester.pump();
    await tester.pump();
    expect(PlaylistPlayback.instance.item, isNull);
    expect(player.state.playing, isFalse);
    expect(find.byTooltip('Close bar'), findsNothing);
    registerGalleryMediaPlayback(
      playlistItemPost(live('https://stream.picarto.tv/live/b.m3u8')),
      playerKey: 'https://stream.picarto.tv/live/b.m3u8',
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
