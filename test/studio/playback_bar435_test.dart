import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §435 playback bar: translucent cover/video background
/// fading into grey at the seek row, and the song name is
/// tappable to open the playing detail.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() => PlaylistPlayback.instance.clear());

  Future<void> pumpBar(WidgetTester tester, PlaylistItem item) async {
    PlaylistPlayback.instance.start(item, item.playableUrl);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChangeNotifierProvider<VideoService>.value(
              value: fakeVideoService(),
              child: const PlaylistPlaybackBar(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('§435 song cover translucent over gradient to grey', (
    tester,
  ) async {
    await pumpBar(
      tester,
      const PlaylistItem(
        id: 435,
        title: 'A Song',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.podcast,
        artist: 'An Artist',
        url: 'https://example.net/song.mp3',
        thumbnailUrl: 'https://example.net/cover.jpg',
      ),
    );
    expect(find.text('A Song'), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsOneWidget);
    final Opacity opacity = tester.widget(
      find.ancestor(
        of: find.byType(CachedNetworkImage),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.opacity, 0.6);
    final Iterable<DecoratedBox> boxes = tester.widgetList<DecoratedBox>(
      find.byType(DecoratedBox),
    );
    final bool gradient = boxes.any((box) {
      final Decoration decoration = box.decoration;
      return decoration is BoxDecoration &&
          decoration.gradient is LinearGradient;
    });
    expect(gradient, isTrue);
    // Song name tappable (opens the playing detail).
    expect(
      find.ancestor(of: find.text('A Song'), matching: find.byType(InkWell)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§435 radio without cover stays grey, name tappable', (
    tester,
  ) async {
    await pumpBar(
      tester,
      const PlaylistItem(
        id: 436,
        title: 'Bronies Radio',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.radio,
        url: 'https://stream.example.net/bronies',
      ),
    );
    expect(find.text('Bronies Radio'), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(
      find.ancestor(
        of: find.text('Bronies Radio'),
        matching: find.byType(InkWell),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§636 video background covers whole bar width', (tester) async {
    const PlaylistItem item = PlaylistItem(
      id: 636,
      title: 'A Video',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.file,
      url: 'https://example.net/video.mp4',
    );
    PlaylistPlayback.instance.start(item, item.playableUrl);
    final VideoService service = fakeVideoService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChangeNotifierProvider<VideoService>.value(
              value: service,
              child: const PlaylistPlaybackBar(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final VideoPlayer player = service.getVideo(item.playableUrl);
    (player.platform as FakePlatformPlayer).setDuration(
      const Duration(seconds: 13),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final Finder leased = find.byType(LeasedVideo);
    expect(leased, findsOneWidget);
    final LeasedVideo background = tester.widget(leased);
    expect(background.fit, BoxFit.cover);
    expect(background.alignment, Alignment.topCenter);
    // Full bar width, not a vertical strip in the middle.
    expect(
      tester.getSize(leased).width,
      tester.getSize(find.byType(PlaylistPlaybackBar)).width,
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });
}
