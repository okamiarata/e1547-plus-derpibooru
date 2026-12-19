import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';
import '../_support/images.dart';
import '../_support/posts.dart';

/// §369 Multimedia mode: categories in its own drawer,
/// Playlist data reused, Streaming sources, Favourites,
/// playback History and Watch Later.
void main() {
  test('§369 mode and drawer categories beside Feeds', () {
    expect(DrawerMode.multimedia.label, 'Multimedia');
    expect(DrawerMode.values.last, DrawerMode.streaming);
    final List<String> paths = [
      for (final destination in rootDestintations)
        if (destination.path.startsWith('/multimedia/')) destination.path,
    ];
    expect(paths, [
      '/multimedia/music',
      '/multimedia/video',
      '/multimedia/radio',
      '/multimedia/podcasts',
      '/multimedia/streaming',
      '/multimedia/new-submissions',
      '/multimedia/timeline',
      '/multimedia/gallery-favourites',
      '/multimedia/favourites',
      '/multimedia/history',
      '/multimedia/watch-later',
    ]);
    // Legacy Playlist route stays, general menu entry gone.
    final legacy = rootDestintations.singleWhere((d) => d.path == '/playlist');
    expect(legacy, isNot(isA<NamedRouterDrawerDestination>()));
  });

  late TestEnvironment env;
  late AppStorage storage;
  late PlaylistRepository playlists;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    playlists = PlaylistRepository(database: env.sqlite);
    final int folder = await playlists.createFolder(
      'Kept folder',
      kind: 'audio',
    );
    await playlists.addItem(
      PlaylistItem(
        folderId: folder,
        title: 'Kept song',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/kept.mp3',
        coverPath: '/tmp/kept-cover.png',
        liked: true,
        watchLater: true,
      ),
    );
    await playlists.addItem(
      const PlaylistItem(
        title: 'Live channel',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.streaming,
        url: 'https://stream.example/live.m3u8',
      ),
    );
  });

  tearDownAll(() => env.dispose());

  testWidgets('§369 Gallery/New/Timeline only music/video', (tester) async {
    final IdentityRepository identities = IdentityRepository(env.sqlite);
    final Identity identity = await identities.add(
      const IdentityRequest(host: 'https://e621.net', username: 'tester'),
    );
    await FollowRepository(
      database: env.sqlite,
    ).add(const FollowRequest(tags: 'wolf'), identity.id);
    final List<Post> posts = [
      samplePost(id: 1, ext: 'mp3', file: 'https://example.com/a.mp3'),
      samplePost(id: 2, ext: 'mp4', file: 'https://example.com/v.mp4'),
      samplePost(id: 3, ext: 'jpg', file: 'https://example.com/i.jpg'),
      samplePost(
        id: 4,
        ext: 'mp3',
        rating: Rating.e,
        file: 'https://example.com/nsfw.mp3',
      ),
    ];
    NewSubmissionsSource source() => NewSubmissionsSource(
      storage: storage,
      subscriptions: TagSubscriptionRepository(database: env.sqlite),
      identities: identities,
      fetcher: ({required identity, required tags, required page}) async =>
          posts,
    );
    Future<void> show(NewSubmissionsPage page) async {
      await tester.pumpWidget(
        env.app(
          page,
          providers: [
            Provider<AppStorage>.value(value: storage),
            ChangeNotifierProvider<IdentityClient>.value(
              value: IdentityClient(database: env.sqlite),
            ),
            Provider<BaseCacheManager>.value(
              value: const NoImageCacheManager(),
            ),
          ],
        ),
      );
      await env.settle(tester, animating: true);
    }

    await show(
      NewSubmissionsPage(
        key: UniqueKey(),
        multimediaFavourites: true,
        source: source(),
      ),
    );
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);
    // §384: exact Feeds copy filtered to audio/video —
    // Favourites/Bookmarks segmented plus Music/Video.
    expect(find.text('Favourites'), findsOneWidget);
    expect(find.text('Bookmarks'), findsOneWidget);
    expect(find.byType(SegmentedButton<int>), findsNWidgets(2));
    await tester.tap(find.text('Video'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Video'), findsOneWidget);

    await show(
      NewSubmissionsPage(
        key: UniqueKey(),
        multimediaNewSubmissions: true,
        source: source(),
      ),
    );
    expect(find.text('New Submissions'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);

    await show(
      NewSubmissionsPage(
        key: UniqueKey(),
        multimediaTimeline: true,
        source: source(),
      ),
    );
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);
  });

  test('§369 marks and streaming persist on Playlist rows', () async {
    final List<PlaylistItem> items = await playlists.allItems();
    final PlaylistItem song = items.singleWhere((i) => i.title == 'Kept song');
    expect(song.coverPath, '/tmp/kept-cover.png');
    expect(song.liked, isTrue);
    expect(song.watchLater, isTrue);
    await playlists.markPlayed(song.id!);
    final PlaylistItem played = (await playlists.allItems()).singleWhere(
      (i) => i.id == song.id,
    );
    expect(played.lastPlayedAt, isNotNull);
    final PlaylistItem stream = items.singleWhere(
      (i) => i.title == 'Live channel',
    );
    expect(stream.isStreaming, isTrue);
    expect(playlistItemDirectlyPlayable(stream), isTrue);
    expect(
      playlistVisibleQueue(
        visibleItems: [stream],
        visibleFolders: const [],
        everyItem: [stream],
        everyFolder: const [],
        expandFolders: false,
        hideNsfw: false,
        sort: PlaylistSort.date,
        ascending: true,
      ),
      isEmpty,
    );
  });

  testWidgets('§369 category pages show marks and streaming', (tester) async {
    Future<void> show(PlaylistSection section, String title) async {
      await tester.pumpWidget(
        env.app(
          PlaylistPage(key: UniqueKey(), title: title, initialSection: section),
          providers: [
            Provider<AppStorage>.value(value: storage),
            Provider<BaseCacheManager>.value(
              value: const NoImageCacheManager(),
            ),
          ],
        ),
      );
      await env.settle(tester, animating: true);
    }

    await show(PlaylistSection.streaming, 'Streaming');
    expect(find.text('Live channel'), findsOneWidget);
    expect(find.byType(SegmentedButton<PlaylistSection>), findsNothing);
    await show(PlaylistSection.favourites, 'Favourites');
    expect(find.text('Kept song'), findsOneWidget);
    await show(PlaylistSection.watchLater, 'Watch Later');
    expect(find.text('Kept song'), findsOneWidget);
    await show(PlaylistSection.history, 'History');
    expect(find.text('Kept song'), findsOneWidget);
  });
}
