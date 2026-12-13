import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// Task 12 (§172): Gallery New Submissions (active source
/// only), Feeds Timeline below New Submissions (text stream,
/// all sources, source header + Manage Subscriptions), Feeds
/// source status dot, and the Characters Timeline (change log
/// of Characters/Stories). Fetching is stubbed; no network,
/// no new schema.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late TagSubscriptionRepository tags;
  late FollowRepository follows;
  late IdentityRepository identities;
  late IdentityClient identityClient;
  late CharacterRepository characters;
  late StudioRepository studio;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    tags = TagSubscriptionRepository(database: env.sqlite);
    follows = FollowRepository(database: env.sqlite);
    identities = IdentityRepository(env.sqlite);
    identityClient = IdentityClient(database: env.sqlite);
    characters = CharacterRepository(database: env.sqlite);
    studio = StudioRepository(database: env.sqlite);
  });

  tearDownAll(() => env.dispose());

  setUp(() async {
    for (final String table in [
      'identities_table',
      'characters_table',
      'character_stories_table',
      'character_chapters_table',
      'studio_history_table',
    ]) {
      await env.sqlite.customStatement('DELETE FROM $table');
    }
    PaintingBinding.instance.imageCache.clear();
  });

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<IdentityClient>.value(value: identityClient),
    ],
  );

  NewSubmissionsSource stubSource(Map<String, List<Post>> byHost) {
    return NewSubmissionsSource(
      storage: storage,
      subscriptions: tags,
      identities: identities,
      fetcher:
          ({
            required Identity identity,
            required List<String> tags,
            required int page,
          }) async => byHost[identity.host] ?? const [],
    );
  }

  Future<Identity> seedSource(
    String host, {
    List<String> subscriptionTags = const ['wolf'],
  }) async {
    final Identity identity = await identities.add(IdentityRequest(host: host));
    for (final String tag in subscriptionTags) {
      await follows.add(FollowRequest(tags: tag), identity.id);
    }
    return identity;
  }

  test('drawer order: Gallery NS, Feeds Timeline below NS', () {
    final List<String?> paths = [
      for (final destination in rootDestintations) destination.path,
    ];
    expect(
      paths.indexOf('/gallery/new-submissions'),
      paths.indexOf('/timeline') + 1,
    );
    expect(
      paths.indexOf('/feeds/timeline'),
      paths.indexOf('/new-submissions') + 1,
    );
    expect(
      paths.indexOf('/feeds/timeline'),
      lessThan(paths.indexOf('/feeds/new-comics')),
    );
  });

  test('feedsTimelineShowsPost: text-only only from text sources', () {
    final Post text = samplePost().copyWith(description: 'hola');
    final Post image = samplePost(file: 'https://example.com/a.jpg');
    expect(feedsTimelineShowsPost(text, 'https://bsky.app'), isTrue);
    expect(feedsTimelineShowsPost(text, 'https://x.com'), isTrue);
    expect(feedsTimelineShowsPost(text, 'https://www.reddit.com'), isTrue);
    expect(feedsTimelineShowsPost(text, 'https://t.me/canal'), isTrue);
    expect(feedsTimelineShowsPost(text, 'https://derpibooru.org'), isFalse);
    expect(feedsTimelineShowsPost(text, 'https://e621.net'), isFalse);
    expect(feedsTimelineShowsPost(image, 'https://derpibooru.org'), isTrue);
  });

  test('feedSourceStatus: amber pending, green ok, red failed', () {
    expect(
      feedSourceStatus(loaded: false, error: null),
      IdentityStatus.warning,
    );
    expect(feedSourceStatus(loaded: true, error: null), IdentityStatus.ok);
    expect(feedSourceStatus(loaded: true, error: 'boom'), IdentityStatus.error);
  });

  test('charactersTimelineEntries merges log + derived, deduped', () {
    final DateTime t1 = DateTime.utc(2026, 12, 1);
    final DateTime t2 = DateTime.utc(2026, 12, 2);
    final DateTime t3 = DateTime.utc(2026, 12, 3);
    final List<StudioActivity> entries = charactersTimelineEntries(
      activity: [
        StudioActivity(
          id: 2,
          action: 'updated',
          section: 'character',
          target: 'Jack',
          detail: 'Fursona',
          createdAt: t3,
        ),
        StudioActivity(
          id: 1,
          action: 'created',
          section: 'request',
          target: 'Creator only',
          createdAt: t3,
        ),
      ],
      characters: [
        // Already logged: no derived duplicate.
        StudioCharacter(name: 'Jack', createdAt: t1, updatedAt: t2),
        // Pre-logging row: derived from its own dates.
        StudioCharacter(name: 'Juno', createdAt: t1, updatedAt: t1),
      ],
      stories: [CharacterStory(title: 'Relato', createdAt: t1, updatedAt: t2)],
    );
    expect(entries.map((e) => '${e.action} ${e.target}'), [
      'updated Jack',
      'updated Relato',
      'created Juno',
    ]);
  });

  displayTest('Gallery New Submissions shows the active source only', (
    tester,
  ) async {
    final Identity derpibooru = await seedSource('https://derpibooru.org');
    await seedSource('https://e621.net', subscriptionTags: ['jack']);
    await tester.pumpWidget(
      wrap(
        NewSubmissionsPage(
          activeSourceOnly: true,
          activeIdentityId: derpibooru.id,
          source: stubSource({
            'https://derpibooru.org': [samplePost()],
            'https://e621.net': [samplePost(id: 9)],
          }),
        ),
      ),
    );
    await env.settle(tester);

    expect(find.text('New Submissions'), findsOneWidget);
    expect(find.text('derpibooru.org'), findsOneWidget);
    expect(find.text('e621.net'), findsNothing);
    expect(find.byType(PostTile), findsOneWidget);
  });

  displayTest('Feeds Timeline: text stream of every source', (tester) async {
    await seedSource('https://derpibooru.org');
    await seedSource('https://bsky.app', subscriptionTags: ['jack']);
    await tester.pumpWidget(
      wrap(
        FeedsTimelinePage(
          source: stubSource({
            'https://derpibooru.org': [
              samplePost(
                file: 'https://example.com/a.jpg',
              ).copyWith(description: 'dibujo nuevo'),
              samplePost(id: 2).copyWith(description: 'texto oculto'),
            ],
            'https://bsky.app': [
              samplePost(id: 3).copyWith(description: 'post de texto'),
            ],
          }),
        ),
      ),
    );
    await env.settle(tester);

    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Manage Subscriptions'), findsOneWidget);
    // Source header (icon + name) above each post.
    expect(find.text('derpibooru.org'), findsOneWidget);
    expect(find.text('bsky.app'), findsOneWidget);
    // Text posts show their text; a text-only post from an
    // image source does not enter the stream.
    expect(find.text('post de texto'), findsOneWidget);
    expect(find.text('dibujo nuevo'), findsOneWidget);
    expect(find.text('texto oculto'), findsNothing);
    expect(find.byType(PostTile), findsNothing);
  });

  displayTest('Characters Timeline logs character/story/chapter changes', (
    tester,
  ) async {
    final int characterId = await characters.insert(
      StudioCharacter(name: 'Jack', type: CharacterType.fursona),
    );
    final StudioCharacter jack = (await characters.get(characterId))!;
    await characters.update(jack.copyWith(species: 'labrador'));
    final int storyId = await characters.insertStory(
      CharacterStory(title: 'Relato de Jack'),
    );
    await characters.insertChapter(
      CharacterChapter(storyId: storyId, title: 'Capítulo 1'),
    );

    final List<StudioActivity> log = (await studio.allActivity())
        .where((e) => e.section == 'character' || e.section == 'story')
        .toList();
    expect(
      log.map((e) => '${e.action} ${e.target}'),
      containsAll(['created Jack', 'updated Jack', 'created Relato de Jack']),
    );
    expect(log.any((e) => e.detail == 'Chapter: Capítulo 1'), isTrue);

    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const CharactersTimelinePage()));
    await env.settle(tester);

    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Recent changes'), findsOneWidget);
    expect(find.text('Created Jack'), findsOneWidget);
    expect(find.text('Updated Jack'), findsOneWidget);
    expect(find.text('Created Relato de Jack'), findsWidgets);
  });
}
