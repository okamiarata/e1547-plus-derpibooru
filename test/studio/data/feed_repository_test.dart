import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// Repository tests for the round-24 feeds tables (`feeds` and
/// `useful_pages`, schema v16) and the useful-pages description
/// (schema v18). Uses an in-memory database — the `onCreate`
/// migration runs the v16/v18 SQL, so this also proves the
/// tables exist on a fresh install.
void main() {
  late AppDatabase database;
  late FeedRepository feeds;
  late UsefulPagesRepository pages;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    database = AppDatabase(NativeDatabase.memory());
    feeds = FeedRepository(database: database);
    pages = UsefulPagesRepository(database: database);
  });

  tearDown(() => database.close());

  group('FeedRepository', () {
    test('insert / all / update / delete round-trips', () async {
      final int id = await feeds.insert(
        FeedSubscription(
          url: 'https://www.flayrah.com/rss.xml',
          title: 'flayrah',
          category: FeedCategory.news,
        ),
      );
      expect(id, isNotNull);

      final List<FeedSubscription> all = await feeds.all();
      expect(all.length, 1);
      expect(all.single.url, 'https://www.flayrah.com/rss.xml');
      expect(all.single.title, 'flayrah');
      expect(all.single.category, FeedCategory.news);

      await feeds.update(
        all.single.copyWith(title: 'Flayrah', category: FeedCategory.community),
      );
      final FeedSubscription updated = (await feeds.all()).single;
      expect(updated.title, 'Flayrah');
      expect(updated.category, FeedCategory.community);

      await feeds.delete(id);
      expect(await feeds.all(), isEmpty);
    });

    test('the URL is unique: a duplicate insert fails', () async {
      await feeds.insert(
        FeedSubscription(url: 'https://www.flayrah.com/rss.xml'),
      );
      expect(
        feeds.insert(FeedSubscription(url: 'https://www.flayrah.com/rss.xml')),
        throwsA(isA<SqliteException>()),
      );
      expect(await feeds.hasUrl('https://www.flayrah.com/rss.xml'), isTrue);
      expect(await feeds.hasUrl('https://example.com/other.xml'), isFalse);
    });

    test('unknown category names read as general', () {
      final FeedSubscription feed = FeedSubscription.fromRow(const {
        'id': 1,
        'url': 'https://example.com/feed',
        'title': null,
        'category': 'mystery',
        'created_at': '2026-12-03T00:00:00.000',
      });
      expect(feed.category, FeedCategory.general);
      expect(feed.displayTitle, 'https://example.com/feed');
    });

    test('NSFW flag and element mark stay together (F-List Groups)', () async {
      const String url =
          'flist-groups://feed?url=https%3A%2F%2Fwww.f-list.net%2Fforum.php%3Fforum%3D1313';
      final int id = await feeds.insert(
        FeedSubscription(url: url, title: 'F-List Groups', nsfw: true),
      );
      // The NSFW section lists element marks: a virtual
      // feed subscribed as NSFW must carry its mark.
      expect(ContentMarks.instance.isElementNsfw('feed-source:$url'), isTrue);
      expect(
        ContentMarks.instance.markedElements(),
        contains('feed-source:$url'),
      );

      await feeds.update((await feeds.all()).single.copyWith(nsfw: false));
      expect(ContentMarks.instance.isElementNsfw('feed-source:$url'), isFalse);

      // A stored NSFW flag without a mark (subscribed
      // before the mark existed) reconciles on read.
      await feeds.update((await feeds.all()).single.copyWith(nsfw: true));
      await ContentMarks.instance.setElementNsfw('feed-source:$url', false);
      await feeds.all();
      expect(ContentMarks.instance.isElementNsfw('feed-source:$url'), isTrue);

      await feeds.delete(id);
      expect(ContentMarks.instance.isElementNsfw('feed-source:$url'), isFalse);
    });
    test('updating without an id throws', () async {
      expect(
        feeds.update(FeedSubscription(url: 'https://example.com/feed')),
        throwsArgumentError,
      );
    });
  });

  group('UsefulPagesRepository', () {
    test('insert / all / update / delete round-trips', () async {
      final int id = await pages.insert(
        UsefulPage(
          title: 'WikiFur',
          url: 'https://en.wikifur.com',
          category: UsefulPageCategory.furry,
        ),
      );
      expect(id, isNotNull);

      final List<UsefulPage> all = await pages.all();
      expect(all.length, 1);
      expect(all.single.title, 'WikiFur');
      expect(all.single.url, 'https://en.wikifur.com');
      expect(all.single.category, UsefulPageCategory.furry);

      await pages.update(
        all.single.copyWith(
          title: 'WikiFur (English)',
          category: UsefulPageCategory.other,
        ),
      );
      final UsefulPage updated = (await pages.all()).single;
      expect(updated.title, 'WikiFur (English)');
      expect(updated.category, UsefulPageCategory.other);

      await pages.delete(id);
      expect(await pages.all(), isEmpty);
    });

    test('the list starts empty and the default category is other', () async {
      expect(await pages.all(), isEmpty);
      final UsefulPage page = UsefulPage.fromRow(const {
        'id': 1,
        'title': 'MLP Wiki',
        'url': 'https://mlp.fandom.com',
        'category': 'brony',
        'created_at': '2026-12-03T00:00:00.000',
      });
      expect(page.category, UsefulPageCategory.brony);
      final UsefulPage fallback = UsefulPage.fromRow(const {
        'id': 2,
        'title': 'X',
        'url': 'https://example.com',
        'category': 'mystery',
        'created_at': '2026-12-03T00:00:00.000',
      });
      expect(fallback.category, UsefulPageCategory.other);
    });

    test('the description round-trips on insert and update', () async {
      final int id = await pages.insert(
        UsefulPage(
          title: 'WikiFur',
          url: 'https://en.wikifur.com',
          category: UsefulPageCategory.furry,
          description: 'The furry encyclopedia',
        ),
      );
      expect((await pages.all()).single.description, 'The furry encyclopedia');

      await pages.update(
        (await pages.all()).single.copyWith(description: 'Furry wiki'),
      );
      expect((await pages.all()).single.description, 'Furry wiki');
      expect((await pages.all()).single.title, 'WikiFur');

      // No description given: it reads as empty, not null.
      await pages.insert(UsefulPage(title: 'X', url: 'https://example.com'));
      expect((await pages.all()).last.description, isEmpty);

      await pages.delete(id);
    });

    test('a row without the description column reads as empty', () {
      final UsefulPage page = UsefulPage.fromRow(const {
        'id': 1,
        'title': 'WikiFur',
        'url': 'https://en.wikifur.com',
        'category': 'furry',
        'created_at': '2026-12-03T00:00:00.000',
      });
      expect(page.description, isEmpty);
    });

    test('updating without an id throws', () async {
      expect(
        pages.update(UsefulPage(title: 'X', url: 'https://example.com')),
        throwsArgumentError,
      );
    });
  });

  group('usefulPageFaviconUrl', () {
    test('derives the site favicon from the page host', () {
      expect(
        usefulPageFaviconUrl('https://en.wikifur.com'),
        'https://en.wikifur.com/favicon.ico',
      );
      expect(
        usefulPageFaviconUrl('https://en.wikifur.com/wiki/Main_Page'),
        'https://en.wikifur.com/favicon.ico',
      );
      expect(
        usefulPageFaviconUrl('https://mlp.fandom.com/wiki/Twilight_Sparkle'),
        'https://mlp.fandom.com/favicon.ico',
      );
      expect(
        usefulPageFaviconUrl('http://localhost:8080/page'),
        'http://localhost:8080/favicon.ico',
      );
    });

    test('returns null when there is no host to ask', () {
      expect(usefulPageFaviconUrl(''), isNull);
      expect(usefulPageFaviconUrl('not a url'), isNull);
      expect(usefulPageFaviconUrl('en.wikifur.com'), isNull);
    });
  });

  group('schema v18 migration', () {
    test('a fresh in-memory database has the description column', () async {
      final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
      addTearDown(sqlite.close);
      expect(sqlite.schemaVersion, 33);
      final List<QueryRow> columns = await sqlite
          .customSelect('PRAGMA table_info(useful_pages)')
          .get();
      expect(
        columns.map((row) => row.read<String>('name')),
        contains('description'),
      );
    });

    test('the v18 SQL upgrades a v16-shaped database, old rows keep '
        'an empty description', () async {
      // A database built from the v16 SQL only, then upgraded
      // with the v18 SQL — the same statements onUpgrade runs
      // for `from < 18`.
      final QueryExecutor executor = NativeDatabase.memory();
      addTearDown(executor.close);
      await executor.ensureOpen(_MigrationTestUserV16());
      await executor.runCustom(feedsTablesV16Sql);
      await executor.runCustom(
        'INSERT INTO useful_pages (title, url, category, created_at) '
        "VALUES ('WikiFur', 'https://en.wikifur.com', 'furry', "
        "'2026-12-03T00:00:00.000')",
      );
      await executor.runCustom(usefulPagesV18Sql);
      final List<Map<String, Object?>> columns = await executor.runSelect(
        'PRAGMA table_info(useful_pages)',
        [],
      );
      expect(columns.map((row) => row['name']), contains('description'));
      // The pre-existing row reads with an empty description.
      final List<Map<String, Object?>> rows = await executor.runSelect(
        'SELECT * FROM useful_pages',
        [],
      );
      expect(rows.single['description'], isNull);
      expect(UsefulPage.fromRow(rows.single).description, isEmpty);
      // And the new column accepts descriptions.
      await executor.runCustom(
        "UPDATE useful_pages SET description = 'The furry encyclopedia' "
        "WHERE title = 'WikiFur'",
      );
      final List<Map<String, Object?>> updated = await executor.runSelect(
        'SELECT description FROM useful_pages',
        [],
      );
      expect(updated.single['description'], 'The furry encyclopedia');
    });
  });
}

/// Minimal [QueryExecutorUser] so a bare executor can be opened
/// for the v16 → v18 upgrade test above.
class _MigrationTestUserV16 extends QueryExecutorUser {
  @override
  int get schemaVersion => 16;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}
