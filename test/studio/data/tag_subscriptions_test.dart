import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/posts.dart';

/// Data-layer tests for dedicated build 3, Part 3 (New
/// Submissions, schema v25): the per-tag add-to-feed toggle
/// (`tag_feed_settings`), the tag-post URL + feed-item
/// conversion, and the multi-source fetch that merges the
/// subscribed tags' posts newest first. Pure repository tests
/// on in-memory databases — no widgets, no network.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    _preferences = await SharedPreferences.getInstance();
  });

  group('schema v25 fresh create', () {
    late AppDatabase sqlite;
    late TagSubscriptionRepository tags;

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      tags = TagSubscriptionRepository(database: sqlite);
    });

    tearDown(() => sqlite.close());

    test('schemaVersion is 30 and tag_feed_settings exists', () async {
      expect(sqlite.schemaVersion, 33);
      // Touch the database so onCreate runs, then ask sqlite.
      await tags.all();
      final List<QueryRow> rows = await sqlite
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND "
            "name = 'tag_feed_settings'",
          )
          .get();
      expect(rows.map((row) => row.read<String>('name')), [
        'tag_feed_settings',
      ]);
    });
  });

  group('TagSubscriptionRepository', () {
    late AppDatabase sqlite;
    late TagSubscriptionRepository tags;
    late FollowRepository follows;
    late IdentityRepository identities;
    late Identity derpibooru;
    late Identity e621;

    setUp(() async {
      sqlite = AppDatabase(NativeDatabase.memory());
      tags = TagSubscriptionRepository(database: sqlite);
      follows = FollowRepository(database: sqlite);
      identities = IdentityRepository(sqlite);
      derpibooru = await identities.add(
        const IdentityRequest(host: 'https://derpibooru.org'),
      );
      e621 = await identities.add(
        const IdentityRequest(host: 'https://e621.net'),
      );
    });

    tearDown(() => sqlite.close());

    Future<void> seed() async {
      await follows.add(const FollowRequest(tags: 'wolf'), derpibooru.id);
      await follows.add(
        const FollowRequest(tags: 'jack', type: FollowType.notify),
        derpibooru.id,
      );
      await follows.add(const FollowRequest(tags: 'wolf'), e621.id);
      // A bookmark follow is not a subscription: it never
      // shows in New Submissions.
      await follows.add(
        const FollowRequest(tags: 'bookmark_tag', type: FollowType.bookmark),
        derpibooru.id,
      );
    }

    test('all() reads update/notify follows on every source', () async {
      await seed();
      final List<TagSubscription> all = await tags.all();
      expect(all.map((s) => (s.host, s.tag, s.type)).toList(), [
        ('https://derpibooru.org', 'jack', FollowType.notify),
        ('https://derpibooru.org', 'wolf', FollowType.update),
        ('https://e621.net', 'wolf', FollowType.update),
      ]);
      // The same tag on two sources is two subscriptions, each
      // with its own toggle.
      expect(all.map((s) => s.identityId).toSet(), {derpibooru.id, e621.id});
    });

    test('the toggle defaults OFF and addToFeed() filters it', () async {
      await seed();
      expect(
        await tags.isAddToFeed(identityId: derpibooru.id, tag: 'wolf'),
        isFalse,
      );
      expect(await tags.addToFeed(), isEmpty);

      await tags.setAddToFeed(
        identityId: derpibooru.id,
        tag: 'wolf',
        value: true,
      );
      expect(
        await tags.isAddToFeed(identityId: derpibooru.id, tag: 'wolf'),
        isTrue,
      );
      // The same tag on e621 is still OFF — the toggle is
      // per (source, tag), not per tag.
      expect(await tags.isAddToFeed(identityId: e621.id, tag: 'wolf'), isFalse);
      final List<TagSubscription> on = await tags.addToFeed();
      expect(on, hasLength(1));
      expect(on.single.host, 'https://derpibooru.org');
      expect(on.single.tag, 'wolf');

      await tags.setAddToFeed(
        identityId: derpibooru.id,
        tag: 'wolf',
        value: false,
      );
      expect(await tags.addToFeed(), isEmpty);
    });

    test('the toggle survives unsubscribe + resubscribe', () async {
      await seed();
      await tags.setAddToFeed(
        identityId: derpibooru.id,
        tag: 'jack',
        value: true,
      );
      final Follow? follow = await follows.getByTags('jack', derpibooru.id);
      await follows.remove(follow!.id);
      expect(await tags.all(), hasLength(2));
      await follows.add(
        const FollowRequest(tags: 'jack', type: FollowType.notify),
        derpibooru.id,
      );
      expect(
        await tags.isAddToFeed(identityId: derpibooru.id, tag: 'jack'),
        isTrue,
      );
    });
  });

  group('tagPostUrl', () {
    test('builds the post page URL per source kind', () {
      expect(
        tagPostUrl('https://derpibooru.org', 1),
        'https://derpibooru.org/images/1',
      );
      expect(tagPostUrl('https://e621.net', 2), 'https://e621.net/posts/2');
      expect(tagPostUrl('https://blep.art', 3), 'https://blep.art/posts/3');
      expect(
        tagPostUrl('https://furaffinity.net', 4),
        'https://www.furaffinity.net/view/4/',
      );
      expect(tagPostUrl('https://x.com', 5), 'https://x.com/i/status/5');
    });

    test('round-trips through the publication-link parser', () {
      for (final (String host, int id, String kind) in [
        ('https://derpibooru.org', 1, 'philomena'),
        ('https://tantabus.ai', 1, 'philomena'),
        ('https://e621.net', 2, 'e621'),
        ('https://blep.art', 3, 'e621'),
        ('https://furaffinity.net', 4, 'furaffinity'),
        ('https://x.com', 5, 'twitter'),
      ]) {
        final parsed = parseCharacterPublicationLink(tagPostUrl(host, id));
        expect(parsed, isNotNull, reason: 'for $host');
        expect(parsed!.kind, kind, reason: 'for $host');
        expect(parsed.id, id, reason: 'for $host');
      }
    });
  });

  group('tagPostToFeedItem', () {
    test('converts a post with author, image and date', () {
      final Post post =
          samplePost(
            id: 7,
            preview: 'https://example.com/preview.jpg',
            uploaderName: 'jack',
          ).copyWith(
            description: 'A sunset piece.',
            createdAt: DateTime.utc(2026, 12, 5, 10),
          );
      final FeedItem item = tagPostToFeedItem(
        post,
        const Identity(
          id: 1,
          host: 'https://derpibooru.org',
          username: null,
          headers: null,
        ),
      );
      expect(item.title, 'A sunset piece.');
      expect(item.link, 'https://derpibooru.org/images/7');
      expect(item.summary, 'by jack');
      expect(item.imageUrl, 'https://example.com/preview.jpg');
      expect(item.published, DateTime.utc(2026, 12, 5, 10));
      expect(item.feedTitle, 'derpibooru.org');
      expect(item.feedUrl, 'https://derpibooru.org');
    });

    test('falls back to Post <id> with no description or author', () {
      final Post post = samplePost(id: 9, uploaderName: null);
      final FeedItem item = tagPostToFeedItem(
        post,
        const Identity(
          id: 2,
          host: 'https://e621.net',
          username: null,
          headers: null,
        ),
      );
      expect(item.title, 'Post 9');
      expect(item.summary, isNull);
      expect(item.link, 'https://e621.net/posts/9');
    });
  });

  group('NewSubmissionsSource', () {
    late AppDatabase sqlite;
    late TagSubscriptionRepository tags;
    late FollowRepository follows;
    late IdentityRepository identities;
    late Identity derpibooru;
    late Identity e621;

    setUp(() async {
      sqlite = AppDatabase(NativeDatabase.memory());
      tags = TagSubscriptionRepository(database: sqlite);
      follows = FollowRepository(database: sqlite);
      identities = IdentityRepository(sqlite);
      derpibooru = await identities.add(
        const IdentityRequest(host: 'https://derpibooru.org'),
      );
      e621 = await identities.add(
        const IdentityRequest(host: 'https://e621.net'),
      );
      await follows.add(const FollowRequest(tags: 'wolf'), derpibooru.id);
      await follows.add(const FollowRequest(tags: 'jack'), e621.id);
    });

    tearDown(() => sqlite.close());

    NewSubmissionsSource sourceWith(
      Map<String, List<Post>> byHost, {
      Set<String> failingHosts = const {},
    }) {
      return NewSubmissionsSource(
        storage: _storage(sqlite),
        subscriptions: tags,
        identities: identities,
        fetcher:
            ({
              required Identity identity,
              required List<String> tags,
              required int page,
            }) async {
              if (failingHosts.contains(identity.host)) {
                throw Exception('boom on ${identity.host}');
              }
              return byHost[identity.host] ?? const [];
            },
      );
    }

    test('merges every source newest first and dedupes', () async {
      final NewSubmissionsSource source = sourceWith({
        'https://derpibooru.org': [
          samplePost().copyWith(createdAt: DateTime.utc(2026, 12, 5)),
          samplePost(id: 2).copyWith(createdAt: DateTime.utc(2026, 12, 3)),
          // Same post twice (two tags matched it): shown once.
          samplePost().copyWith(createdAt: DateTime.utc(2026, 12, 5)),
        ],
        'https://e621.net': [
          samplePost(id: 9).copyWith(createdAt: DateTime.utc(2026, 12, 4)),
        ],
      });
      final NewSubmissionsLoad load = await source.fetchPage(1);
      expect(load.errors, isEmpty);
      expect(load.posts.map((p) => (p.identity.host, p.post.id)).toList(), [
        ('https://derpibooru.org', 1),
        ('https://e621.net', 9),
        ('https://derpibooru.org', 2),
      ]);
    });

    test('one dead source does not hide the others', () async {
      final NewSubmissionsSource source = sourceWith(
        {
          'https://e621.net': [
            samplePost(id: 9).copyWith(createdAt: DateTime.utc(2026, 12, 4)),
          ],
        },
        failingHosts: {'https://derpibooru.org'},
      );
      final NewSubmissionsLoad load = await source.fetchPage(1);
      expect(load.posts.map((p) => p.post.id), [9]);
      expect(load.errors.keys, ['derpibooru.org']);
    });

    test('hung source times out, others paint partial (§153)', () async {
      final NewSubmissionsSource source = NewSubmissionsSource(
        storage: _storage(sqlite),
        subscriptions: tags,
        identities: identities,
        fetcher:
            ({
              required Identity identity,
              required List<String> tags,
              required int page,
            }) {
              if (identity.host.contains('derpibooru')) {
                return Completer<List<Post>>().future;
              }
              return Future.value([samplePost(id: 9)]);
            },
      );
      final List<NewSubmissionsLoad> partials = [];
      final NewSubmissionsLoad load = await source.fetchPage(
        1,
        onPartial: partials.add,
        sourceTimeout: const Duration(milliseconds: 50),
      );
      expect(load.posts.map((p) => p.post.id), [9]);
      expect(load.errors.keys, ['derpibooru.org']);
      expect(load.errors.values.single, contains('too long'));
      // The fast source painted before the hung one timed out.
      expect(partials.first.posts.map((p) => p.post.id), [9]);
    });

    test('addToFeedOnly keeps OFF tags out of the main feed', () async {
      await tags.setAddToFeed(identityId: e621.id, tag: 'jack', value: true);
      final NewSubmissionsSource source = sourceWith({
        'https://derpibooru.org': [samplePost()],
        'https://e621.net': [samplePost(id: 9)],
      });
      final NewSubmissionsLoad all = await source.fetchPage(1);
      expect(all.posts.map((p) => p.post.id).toSet(), {1, 9});

      final NewSubmissionsLoad on = await source.fetchPage(
        1,
        addToFeedOnly: true,
      );
      expect(on.posts.map((p) => p.post.id), [9]);
      expect(await source.hasAddToFeedTags(), isTrue);

      final List<FeedItem> items = await source.fetchFeedItems();
      expect(items.map((i) => i.link), ['https://e621.net/posts/9']);
    });

    test('no subscriptions means no posts and no feed tags', () async {
      final AppDatabase empty = AppDatabase(NativeDatabase.memory());
      final NewSubmissionsSource source = NewSubmissionsSource(
        storage: _storage(empty),
        subscriptions: TagSubscriptionRepository(database: empty),
        identities: IdentityRepository(empty),
        fetcher:
            ({
              required Identity identity,
              required List<String> tags,
              required int page,
            }) async => [samplePost()],
      );
      addTearDown(() => empty.close());
      final NewSubmissionsLoad load = await source.fetchPage(1);
      expect(load.posts, isEmpty);
      expect(await source.hasAddToFeedTags(), isFalse);
      expect(await source.fetchFeedItems(), isEmpty);
    });
  });

  group('migration v24 -> v25', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('build3_migration_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('existing rows survive and the toggle table appears', () async {
      final File file = File('${tempDir.path}/v24.db');
      // Build a v24-shaped database: a bare GeneratedDatabase
      // with schemaVersion 24 runs no v25 DDL on it.
      final _V24Database v24 = _V24Database(NativeDatabase(file));
      await v24.customStatement('''
        CREATE TABLE IF NOT EXISTS feeds (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          url TEXT NOT NULL UNIQUE,
          title TEXT,
          category TEXT NOT NULL DEFAULT 'general',
          created_at TEXT NOT NULL
        )
      ''');
      await v24.customStatement('''
        INSERT INTO feeds (url, title, category, created_at)
        VALUES ('https://www.flayrah.com/rss.xml', 'flayrah', 'news',
        '2026-12-03T00:00:00.000')
      ''');
      // The v24 shape of the tables the toggle join reads
      // (drift's identities/follows tables, no v25 columns).
      await v24.customStatement('''
        CREATE TABLE identities_table (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          host TEXT NOT NULL,
          username TEXT NOT NULL DEFAULT '',
          headers TEXT
        )
      ''');
      await v24.customStatement('''
        CREATE TABLE follows_table (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          tags TEXT NOT NULL,
          title TEXT,
          alias TEXT,
          type TEXT NOT NULL,
          latest INTEGER,
          unseen INTEGER,
          thumbnail TEXT,
          updated TEXT
        )
      ''');
      await v24.customStatement('''
        CREATE TABLE follows_identities_table (
          identity INTEGER NOT NULL,
          follow INTEGER NOT NULL,
          PRIMARY KEY (identity, follow)
        )
      ''');
      // The v24 shape of the story tables the v26 fanfic
      // migration alters (a real v24 database has them).
      await v24.customStatement('''
        CREATE TABLE character_stories_table (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL
        )
      ''');
      await v24.customStatement('''
        CREATE TABLE character_chapters_table (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          story_id INTEGER NOT NULL,
          title TEXT NOT NULL
        )
      ''');
      await v24.customStatement('''
        INSERT INTO identities_table (host, username)
        VALUES ('https://derpibooru.org', '')
      ''');
      await v24.customStatement('''
        INSERT INTO follows_table (tags, type)
        VALUES ('wolf', 'update')
      ''');
      await v24.customStatement('''
        INSERT INTO follows_identities_table (identity, follow)
        VALUES (1, 1)
      ''');
      await v24.close();

      // Reopen with the app database: the 24 -> 26 upgrade runs.
      final AppDatabase sqlite = AppDatabase(NativeDatabase(file));
      expect(sqlite.schemaVersion, 33);
      final FeedRepository feeds = FeedRepository(database: sqlite);
      final List<FeedSubscription> kept = await feeds.all();
      expect(kept, hasLength(1));
      expect(kept.single.url, 'https://www.flayrah.com/rss.xml');

      final TagSubscriptionRepository tags = TagSubscriptionRepository(
        database: sqlite,
      );
      final List<QueryRow> rows = await sqlite
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND "
            "name = 'tag_feed_settings'",
          )
          .get();
      expect(rows, hasLength(1));
      // The pre-migration follow reads back with the toggle
      // defaulting OFF on the migrated database.
      final List<TagSubscription> subscriptions = await tags.all();
      expect(subscriptions, hasLength(1));
      expect(subscriptions.single.tag, 'wolf');
      expect(subscriptions.single.addToFeed, isFalse);
      await sqlite.close();
    });
  });
}

/// A bare database with schemaVersion 24 and no tables, used to
/// build a v24-shaped file for the migration test. Its own
/// migration does nothing (no tables to create), so the file it
/// writes stays at v24 until [AppDatabase] reopens it.
class _V24Database extends GeneratedDatabase {
  _V24Database(super.e);

  @override
  int get schemaVersion => 24;

  @override
  List<TableInfo> get allTables => const [];

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => const [];
}

/// A real [AppStorage] for a data test: the source only needs
/// the sqlite database (the fetcher seam answers instead of any
/// network), never the preferences or the cache contents.
AppStorage _storage(AppDatabase database) => AppStorage(
  preferences: _preferences,
  temporaryFiles: '.',
  queryCache: CachedQuery.asNewInstance(),
  sqlite: database,
);

late SharedPreferences _preferences;
