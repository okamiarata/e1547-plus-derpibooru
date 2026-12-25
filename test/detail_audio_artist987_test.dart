import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';
import '_support/video.dart';

/// §987 (Okami 2026-12-24 16:36 CST Newgrounds podcast
/// detail: «El reproductor debajo del thumbnail esta muy
/// pegado a el artista»; 16:37 CST flechita: «sale
/// recortado del lado izquierdo, y en la barra de
/// reproducción no se esta agregando el fondo con
/// blur»). The expanded route already lives in the
/// menu layout's content area, so insetting by the rail
/// again cropped its left; and the §971 reserve ends
/// the stage above the bar, so the transparent expanded
/// bar sat on black instead of the one general blur.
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

  testWidgets('§987 audio detail bar clears the artist row', (tester) async {
    final VideoService videos = fakeVideoService();
    addTearDown(videos.dispose);
    tester.view.physicalSize = const Size(1700, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: videos,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Detail media box shape (page.dart
                  // image() §987): 24 below a player.
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: 475,
                        maxHeight: 760,
                      ),
                      child: const AnimatedSize(
                        duration: Duration(milliseconds: 200),
                        child: Center(
                          child: SizedBox(
                            width: 1296,
                            child: MediaAudioPlayer(
                              url: 'https://example.com/podcast.mp3',
                              cover: ColoredBox(color: Colors.red),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Text('Oceanview56'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    final Rect bar = tester.getRect(find.byType(VideoBar));
    final Rect artist = tester.getRect(find.text('Oceanview56'));
    expect(
      artist.top - bar.bottom,
      greaterThanOrEqualTo(12),
      reason: 'seek row must clear the artist row, not sit on it',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§987 expanded in content area: no double inset, bar blur', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem item = PlaylistItem(
      title: 'Oceanview Podcast',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.gallery,
      artist: 'Oceanview56',
      sourceHost: 'newgrounds.com',
      url: 'https://www.newgrounds.com/audio/listen/1',
      filePath: 'https://example.com/podcast.mp3',
      thumbnailUrl: 'https://example.com/cover.jpg',
      tags: ['audio'],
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
          // Real shell shape: the menu layout already
          // inset the Navigator/content beside the rail
          // (scope), the bar shell spans the panel.
          child: PlaybackContentAreaScope(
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
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Expand'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(playbackExpanded.value, isTrue);
    // Stage starts at the content edge (0 in this
    // harness, where the scope marks it already
    // inset) — never rail-width further right.
    final Finder title = find.byKey(
      const ValueKey('playback-expanded-titlebar'),
    );
    expect(tester.getTopLeft(title).dx, 0);
    // Expanded bar carries the blur continuation.
    expect(
      find.byKey(const ValueKey('playback-bar-expanded-blur')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
