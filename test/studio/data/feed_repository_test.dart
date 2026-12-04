import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Repository tests for the round-24 feeds tables (`feeds` and
/// `useful_pages`, schema v16). Uses an in-memory database — the
/// `onCreate` migration runs the v16 SQL, so this also proves
/// the tables exist on a fresh install.
void main() {
  late AppDatabase database;
  late FeedRepository feeds;
  late UsefulPagesRepository pages;

  setUp(() {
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

    test('updating without an id throws', () async {
      expect(
        pages.update(UsefulPage(title: 'X', url: 'https://example.com')),
        throwsArgumentError,
      );
    });
  });
}
