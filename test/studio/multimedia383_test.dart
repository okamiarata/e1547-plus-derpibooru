import 'package:e1547/app/app.dart';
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

/// §383 mode homes: Multimedia Home shows recent items
/// of every section (not Music alone), titled with the
/// mode name + Home; Creator/Fiction homes same title.
void main() {
  test('§383 home titles carry the mode name', () {
    expect(DrawerMode.creator.homeTitle, 'Creator Home');
    expect(DrawerMode.characters.homeTitle, 'Fiction Home');
    expect(DrawerMode.multimedia.homeTitle, 'Multimedia Home');
  });

  test('§383 recent sections follow category rules', () {
    PlaylistItem item(
      String title, {
      PlaylistMediaKind kind = PlaylistMediaKind.audio,
      PlaylistSourceKind source = PlaylistSourceKind.link,
      bool liked = false,
      bool watchLater = false,
      bool nsfw = false,
      DateTime? played,
      int day = 1,
    }) => PlaylistItem(
      title: title,
      mediaKind: kind,
      sourceKind: source,
      url: 'https://example.com/$title',
      liked: liked,
      watchLater: watchLater,
      nsfw: nsfw,
      lastPlayedAt: played,
      createdAt: DateTime(2026, 12, day),
    );
    final sections = multimediaHomeSections([
      item('old song', day: 1),
      item('new song', day: 3, liked: true, played: DateTime(2026, 12, 4)),
      item('clip', kind: PlaylistMediaKind.video, day: 2),
      item('station', source: PlaylistSourceKind.radio),
      item(
        'live',
        kind: PlaylistMediaKind.video,
        source: PlaylistSourceKind.streaming,
      ),
      item('later', watchLater: true),
      item('adult', nsfw: true, day: 9),
    ], hideNsfw: true);
    expect(sections[PlaylistSection.audio]!.map((i) => i.title), [
      'new song',
      'old song',
      'later',
    ]);
    expect(sections[PlaylistSection.video]!.single.title, 'clip');
    expect(sections[PlaylistSection.radio]!.single.title, 'station');
    expect(sections[PlaylistSection.streaming]!.single.title, 'live');
    expect(sections[PlaylistSection.favourites]!.single.title, 'new song');
    expect(sections[PlaylistSection.history]!.single.title, 'new song');
    expect(sections[PlaylistSection.watchLater]!.single.title, 'later');
  });

  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    final playlists = PlaylistRepository(database: env.sqlite);
    await playlists.addItem(
      const PlaylistItem(
        title: 'Home song',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/song.mp3',
      ),
    );
    await playlists.addItem(
      const PlaylistItem(
        title: 'Home clip',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/clip.mp4',
      ),
    );
    await playlists.addItem(
      const PlaylistItem(
        title: 'Home radio',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.radio,
        url: 'https://example.com/stream',
      ),
    );
  });

  testWidgets('§383 Multimedia Home shows every section', (tester) async {
    await tester.pumpWidget(
      env.app(
        const MultimediaHomePage(),
        providers: [
          Provider<AppStorage>.value(value: storage),
          Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Multimedia Home'), findsOneWidget);
    expect(find.text('Home song'), findsOneWidget);
    expect(find.text('Home clip'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Timeline'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await env.settle(tester, animating: true);
    expect(find.text('New Submissions'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await env.settle(tester, animating: true);
    expect(find.text('Gallery Favourites & Bookmarks'), findsOneWidget);
  });
}
