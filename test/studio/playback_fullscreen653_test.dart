import 'dart:convert';
import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §653: expanding a song showed its cover at thumbnail
/// intrinsic size, small and centered in a black void,
/// instead of unrolling the player to fullscreen. The
/// media must fill the main area above the bar controls
/// (song cover full area, video full width contained),
/// tap pauses, drag/arrow minimize, same player.
void main() {
  setUpAll(() async => initializeTestApp());
  tearDown(() {
    PlaylistPlayback.instance.clear();
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
    playbackBarHeight.value = 0;
  });

  Future<GlobalKey<NavigatorState>> pumpShell(
    WidgetTester tester,
    VideoService service,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<VideoService>.value(
        value: service,
        child: MaterialApp(
          navigatorKey: navigatorKey,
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
          home: const Scaffold(body: Text('artist page')),
        ),
      ),
    );
    await tester.pump();
    return navigatorKey;
  }

  testWidgets('§653 song cover fills main area, not thumbnail size', (
    tester,
  ) async {
    final File cover = File(
      '${Directory.systemTemp.path}/fluffyhoofs653_cover.png',
    );
    // 1x1 PNG: intrinsic size is tiny on purpose.
    cover.writeAsBytesSync(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
      ),
    );
    final PlaylistItem song = PlaylistItem(
      id: 653,
      title: 'Pokemon Sun & Moon: Battle Version',
      artist: 'culex',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/music/battle.mp3',
      coverPath: cover.path,
    );
    PlaylistPlayback.instance.start(song, song.playableUrl);
    final VideoService service = fakeVideoService();
    await pumpShell(tester, service);
    final VideoPlayer player = service.getVideo(song.playableUrl);
    await player.play();
    await tester.pump();

    await tester.tap(find.byTooltip('Expand'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(playbackExpanded.value, isTrue);
    expect(player.state.playing, isTrue);

    final Finder coverFinder = find.byKey(
      const ValueKey('playback-fullscreen-cover'),
    );
    expect(coverFinder, findsOneWidget);
    final Size size = tester.getSize(coverFinder);
    // Full width and the whole main area above the bar
    // (~844 - 160), never the 1x1 intrinsic thumbnail.
    expect(size.width, 390);
    expect(size.height, greaterThan(600));
    expect(tester.getTopLeft(coverFinder).dy, 0);

    // Tap pauses/resumes on the same player.
    await tester.tapAt(const Offset(195, 200));
    await tester.pump(const Duration(milliseconds: 800));
    expect(player.state.playing, isFalse);
    await tester.tapAt(const Offset(195, 200));
    await tester.pump(const Duration(milliseconds: 800));
    expect(player.state.playing, isTrue);

    // Arrow down minimizes without stopping.
    await tester.tap(find.byTooltip('Minimize'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(player.state.playing, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  test('§653 bar like only moves the playing post', () {
    const PlaylistItem first = PlaylistItem(
      id: 1,
      title: 'first',
      artist: 'a',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.gallery,
      sourceHost: 'derpibooru.org',
      sourcePostId: 3949965,
      filePath: '/v/1.mp4',
    );
    const PlaylistItem second = PlaylistItem(
      id: 2,
      title: 'second',
      artist: 'b',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.gallery,
      sourceHost: 'e621.net',
      sourcePostId: 3949965,
      filePath: '/v/2.mp4',
    );
    PlaylistPlayback.instance.start(first, first.playableUrl);
    expect(PlaylistPlayback.instance.setItemLikedFor(first, true), isTrue);
    expect(PlaylistPlayback.instance.item?.liked, isTrue);
    // Another video starts: the previous like resolving
    // late must not paint or revert the new heart, even
    // with the same numeric post id on another source.
    PlaylistPlayback.instance.start(second, second.playableUrl);
    expect(PlaylistPlayback.instance.setItemLikedFor(first, false), isFalse);
    expect(PlaylistPlayback.instance.item?.liked, isFalse);
    expect(PlaylistPlayback.instance.setItemLikedFor(second, true), isTrue);
    expect(PlaylistPlayback.instance.item?.liked, isTrue);
  });

  testWidgets('§653 video fills full width contained', (tester) async {
    const PlaylistItem video = PlaylistItem(
      id: 654,
      title: 'video',
      artist: 'artist',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/video/clip.mp4',
    );
    PlaylistPlayback.instance.start(video, video.playableUrl);
    final VideoService service = fakeVideoService();
    await pumpShell(tester, service);
    final VideoPlayer player = service.getVideo(video.playableUrl);
    await player.play();
    await tester.pump();

    await tester.tap(find.byTooltip('Expand'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    final Finder videoFinder = find.byKey(
      const ValueKey('playback-fullscreen-video'),
    );
    expect(videoFinder, findsOneWidget);
    expect(tester.getSize(videoFinder).width, 390);

    // Drag down minimizes, playback continues.
    await tester.dragFrom(const Offset(195, 200), const Offset(0, 220));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(playbackExpanded.value, isFalse);
    expect(player.state.playing, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§653 split panels keep separate bars and likes', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final VideoService service = fakeVideoService();
    const PlaylistItem left = PlaylistItem(
      id: 11,
      title: 'Left song',
      artist: 'a',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/music/left.mp3',
    );
    const PlaylistItem right = PlaylistItem(
      id: 22,
      title: 'Right song',
      artist: 'b',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/music/right.mp3',
    );
    late PlaylistPlayback leftPlayback;
    late PlaylistPlayback rightPlayback;
    await tester.pumpWidget(
      ChangeNotifierProvider<VideoService>.value(
        value: service,
        child: MaterialApp(
          home: Row(
            children: [
              Expanded(
                child: PanelPlaybackShell(
                  child: Builder(
                    builder: (context) {
                      leftPlayback = PlaylistPlayback.of(context);
                      return const Scaffold(body: Text('left panel'));
                    },
                  ),
                ),
              ),
              Expanded(
                child: PanelPlaybackShell(
                  child: Builder(
                    builder: (context) {
                      rightPlayback = PlaylistPlayback.of(context);
                      return const Scaffold(body: Text('right panel'));
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(identical(leftPlayback, rightPlayback), isFalse);
    leftPlayback.start(left, left.playableUrl);
    rightPlayback.start(right, right.playableUrl);
    await tester.pump();
    // Each panel bar shows only its own playing item.
    expect(find.textContaining('Left song'), findsWidgets);
    expect(find.textContaining('Right song'), findsWidgets);
    // Liking the left session never moves the right heart.
    expect(leftPlayback.setItemLikedFor(left, true), isTrue);
    await tester.pump();
    expect(leftPlayback.item?.liked, isTrue);
    expect(rightPlayback.item?.liked, isFalse);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
