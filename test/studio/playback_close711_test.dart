import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §711 (Okami 2026-12-19 00:07 CST, §705–§708 phone):
/// closing the playback bar to watch an anime episode
/// fullscreen left a black box under the video — the
/// bar's reserved height with no bar in it, and the
/// detail re-adopting the embed could resurrect it.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.dismissedEmbedKey = null;
    EmbedPlayerControls.clearForTest();
    fullscreenMenuHiddenCount.value = 0;
  });

  PlaylistItem episode() => const PlaylistItem(
    title: 'Aoi Kokuhaku',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'Hanime',
    sourceHost: 'hanime.tv',
    url: 'https://hanime.tv/videos/hentai/aoi-kokuhaku',
    tags: ['streaming', 'video'],
  );

  testWidgets('§711 closing embed bar leaves no black reserve', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PlaylistPlayback session = PlaylistPlayback();
    addTearDown(session.dispose);
    final PlaylistItem item = episode();
    final List<bool?> plays = [];
    EmbedPlayerControls.register(
      scope: session,
      url: item.playableUrl,
      control: ({bool? play, bool? muted}) async => plays.add(play),
    );
    session.start(item, item.playableUrl);
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<VideoService>.value(
          value: fakeVideoService(),
          child: PanelPlaybackShell(
            playback: session,
            child: const ColoredBox(
              key: Key('content'),
              color: Colors.black,
              child: SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    // Bar open: content ends above it.
    expect(
      tester.getRect(find.byKey(const Key('content'))).bottom,
      lessThan(800),
    );
    expect(find.byIcon(Icons.close), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    await tester.pump();
    // Bar closed: no session, no reserve, episode not
    // paused (its own surface keeps playing fullscreen).
    expect(session.item, isNull);
    expect(plays, isNot(contains(false)));
    expect(tester.getRect(find.byKey(const Key('content'))).bottom, 800);
    expect(find.byIcon(Icons.close), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });

  test('§711 dismissed embed is not re-adopted, explicit play is', () {
    final PlaylistItem item = episode();
    PlaylistPlayback.instance.start(item, item.playableUrl);
    PlaylistPlayback.instance.clear(userStopped: true, pauseEmbed: false);
    expect(PlaylistPlayback.instance.dismissedEmbedKey, item.playableUrl);
    // Detail/fullscreen adoption: no resurrection.
    registerGalleryMediaPlayback(
      playlistItemPost(item),
      playerKey: item.playableUrl,
      host: 'hanime.tv',
    );
    expect(PlaylistPlayback.instance.item, isNull);
    // Leaving the detail forgets the dismissal.
    PlaylistPlayback.instance.forgetDismissedEmbed(item.playableUrl);
    registerGalleryMediaPlayback(
      playlistItemPost(item),
      playerKey: item.playableUrl,
      host: 'hanime.tv',
    );
    expect(PlaylistPlayback.instance.item, isNotNull);
    // Media-session stop still pauses and dismisses.
    PlaylistPlayback.instance.clear(userStopped: true);
    expect(PlaylistPlayback.instance.dismissedEmbedKey, item.playableUrl);
    // Explicit play clears the dismissal.
    PlaylistPlayback.instance.start(item, item.playableUrl);
    expect(PlaylistPlayback.instance.dismissedEmbedKey, isNull);
    expect(PlaylistPlayback.instance.item, isNotNull);
  });
}
