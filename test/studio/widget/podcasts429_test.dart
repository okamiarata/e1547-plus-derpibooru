import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §429: Multimedia sources carry Gallery-style category
/// headings and a type label underneath (Music/Radio/
/// Podcast/Video/Streaming), and Podcasts is a Multimedia
/// section in the menu/Home/Add flow.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StreamingSourcesRepository sources;
  late PlaylistRepository playlist;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    sources = StreamingSourcesRepository(database: env.sqlite);
    playlist = PlaylistRepository(database: env.sqlite);
    await sources.add(
      const StreamingSource(
        name: 'My Bandcamp',
        kind: StreamingSourceKind.bandcamp,
        baseUrl: 'https://artist.bandcamp.com',
      ),
    );
    await sources.add(
      const StreamingSource(
        name: 'Furry Podcast',
        kind: StreamingSourceKind.podcastRss,
        baseUrl: 'https://example.com/feed.xml',
      ),
    );
    await playlist.addItem(
      const PlaylistItem(
        title: 'Episode one',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.podcast,
        url: 'https://example.com/ep1.mp3',
        tags: ['podcast'],
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  test('§429 preset categories and podcast RSS episodes', () {
    expect(
      streamingPreset(StreamingSourceKind.bandcamp).category,
      MultimediaSourceCategory.music,
    );
    expect(
      streamingPreset(StreamingSourceKind.podcastRss).category.sourceLabel,
      'Podcast source',
    );
    expect(
      streamingPreset(StreamingSourceKind.youtube).category,
      MultimediaSourceCategory.video,
    );
    expect(
      streamingPreset(StreamingSourceKind.twitch).category,
      MultimediaSourceCategory.streaming,
    );
    final List<StreamingEntry> episodes = parsePodcastRss(
      '<rss><channel><item><title>Ep &amp; One</title>'
      '<enclosure url="https://example.com/ep1.mp3" type="audio/mpeg"/>'
      '<itunes:image href="https://example.com/cover.jpg"/></item>'
      '</channel></rss>',
      const StreamingSource(
        name: 'Feed',
        kind: StreamingSourceKind.podcastRss,
        baseUrl: 'https://example.com/feed.xml',
      ),
    );
    expect(episodes.single.title, 'Ep & One');
    expect(episodes.single.url, 'https://example.com/ep1.mp3');
    expect(episodes.single.thumbnailUrl, 'https://example.com/cover.jpg');
    expect(episodes.single.playlistSourceKind, PlaylistSourceKind.podcast);
  });

  testWidgets('§429 sources sheet categories and type labels', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const MultimediaHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    // Podcasts in Home (At a glance + recent section).
    expect(find.text('Podcasts'), findsWidgets);
    expect(find.text('Episode one'), findsWidgets);
    await tester.tap(find.byTooltip('Sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Music'), findsWidgets);
    expect(find.text('Music source'), findsOneWidget);
    expect(find.text('Podcasts'), findsWidgets);
    expect(find.text('Podcast source'), findsOneWidget);
    expect(find.text('Furry Podcast'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§429 Podcasts section and Add manually preselect', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const PlaylistPage(
          title: 'Podcasts',
          initialSection: PlaylistSection.podcast,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Episode one'), findsWidgets);
    expect(find.byIcon(Icons.podcasts_outlined), findsWidgets);
    await tester.tap(find.byTooltip('Add to Playlist'));
    await env.settle(tester, animating: true);
    expect(find.text('Add manually'), findsOneWidget);
    await tester.tap(find.text('Add manually'));
    await env.settle(tester, animating: true);
    expect(find.text('Podcast'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
