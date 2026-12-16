import 'dart:math';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';
import '../_support/images.dart';
import '../_support/video.dart';

/// §469: tapping the playback-bar name did nothing — the
/// bar rides above the Navigator and had no
/// MenuNavigatorScope, so it navigated from a context with
/// no Navigator. §470: previous/next, like, bookmark and
/// playback mode live in the same bar row, compact, the
/// bar does not grow.
void main() {
  late TestEnvironment env;
  late IdentityClient identities;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    identities = IdentityClient(database: env.sqlite);
    final Identity tester = await identities.add(
      IdentityRequest(host: env.fake.url, username: 'tester'),
    );
    await identities.activate(tester.id);
  });

  tearDownAll(() async {
    identities.dispose();
    await env.dispose();
  });

  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.mode = PlaylistPlaybackMode.off;
  });

  PlaylistItem song(int id) => PlaylistItem(
    id: id,
    title: 'Song $id',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.link,
    artist: 'An Artist',
    url: 'https://example.net/song$id.mp4',
  );

  test('§470 completion index follows the mode', () {
    final PlaylistPlayback playback = PlaylistPlayback.instance;
    playback.start(
      song(1),
      'k1',
      queue: [song(1), song(2), song(3)],
      queueIndex: 2,
    );
    playback.mode = PlaylistPlaybackMode.off;
    expect(playback.completionIndex(), isNull);
    playback.mode = PlaylistPlaybackMode.repeatAll;
    expect(playback.completionIndex(), 0);
    playback.mode = PlaylistPlaybackMode.repeatOne;
    expect(playback.completionIndex(), isNull);
    playback.mode = PlaylistPlaybackMode.shuffle;
    for (int i = 0; i < 20; i++) {
      final int? next = playback.completionIndex(random: Random(i));
      expect(next, isNotNull);
      expect(next, isNot(2));
    }
    playback.cycleMode();
    expect(playback.mode, PlaylistPlaybackMode.off);
  });

  testWidgets('§469/§470 bar in the shell: name opens, controls fit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
    addTearDown(() {
      drawerExpandedSwitch.value = false;
      drawerCollapsedSwitch.value = false;
    });
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    PlaylistPlayback.instance.start(
      song(1),
      song(1).playableUrl,
      queue: [song(1), song(2)],
      queueIndex: 0,
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Client>.value(value: env.client),
          Provider<Client?>.value(value: env.client),
          Provider<AppStorage>.value(value: env.client.storage),
          Provider<Settings>.value(value: env.settings),
          Provider<ImageCacheSize?>.value(value: null),
          Provider<PostFilter?>.value(value: null),
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
          ChangeNotifierProvider<TraitsClient>.value(
            value: TraitsClient(database: env.sqlite),
          ),
          ChangeNotifierProvider<VideoService>.value(value: fakeVideoService()),
          Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
          NavigationProvider(
            destinations: [
              NamedRouterDrawerDestination(
                name: 'Home',
                icon: const Icon(Icons.home),
                path: '/',
                builder: (_) => const Scaffold(body: Text('home page')),
              ),
            ],
            drawerHeader: (context) => const CurrentIdentityTile(),
            drawerRailAvatar: (context) => const UserRailAvatar(),
          ),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          // Like the app shell: menu layout wraps the
          // Navigator, playback bar rides over the content.
          builder: (context, child) => RouterDrawerMenuLayout(
            navigatorKey: navigatorKey,
            child: Stack(
              children: [
                child!,
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: PlaylistPlaybackBar(),
                ),
              ],
            ),
          ),
          home: const Scaffold(body: Center(child: Text('content'))),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // §470 controls in the row: like, bookmark, previous,
    // next, mode — compact, one row.
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    expect(find.byIcon(Icons.skip_previous), findsOneWidget);
    expect(find.byIcon(Icons.skip_next), findsOneWidget);
    expect(find.byIcon(Icons.repeat), findsOneWidget);
    final double barTop = tester.getTopLeft(find.text('Song 1')).dy;
    expect(barTop, greaterThan(650));
    // §522: controls below the title, above the progress
    // line — never beside the title.
    final double titleBottom = tester.getBottomLeft(find.text('Song 1')).dy;
    final double controlsY = tester
        .getCenter(find.byIcon(Icons.skip_previous))
        .dy;
    expect(controlsY, greaterThan(titleBottom));
    expect(
      controlsY,
      lessThan(tester.getTopLeft(find.byType(Slider).first).dy),
    );

    // Like toggles in place; mode cycles.
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pump();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(PlaylistPlayback.instance.item!.liked, isTrue);
    await tester.tap(find.byIcon(Icons.repeat));
    await tester.pump();
    expect(PlaylistPlayback.instance.mode, PlaylistPlaybackMode.repeatAll);

    // §469 tapping the name opens the playing detail.
    await tester.tap(find.text('Song 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PostDetail), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
  testWidgets('§474 music also gets the playback bar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider<VideoService>.value(
            value: fakeVideoService(),
            child: const PlaylistPlaybackBar(),
          ),
        ),
      ),
    );
    const List<PlaylistItem> items = [
      PlaylistItem(
        id: 474,
        title: 'Just Music',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.net/music.mp3',
      ),
      PlaylistItem(
        id: 475,
        title: 'A Radio',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.radio,
        url: 'https://example.net/stream',
      ),
      PlaylistItem(
        id: 476,
        title: 'A Video',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.net/video.mp4',
      ),
      PlaylistItem(
        id: 477,
        title: 'A Podcast',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.podcast,
        url: 'https://example.net/podcast.mp3',
      ),
      PlaylistItem(
        id: 478,
        title: 'A Stream',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.streaming,
        url: 'https://example.net/live.m3u8',
      ),
    ];
    for (final PlaylistItem item in items) {
      PlaylistPlayback.instance.start(item, item.playableUrl);
      await tester.pump();
      expect(find.text(item.title), findsOneWidget, reason: item.title);
      expect(find.byTooltip('Stop'), findsOneWidget, reason: item.title);
    }
    await tester.pump(const Duration(seconds: 26));
  });
}
