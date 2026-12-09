import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Part C data tests: the offline Saved flag + content snapshot
/// on `feed_marks` (schema v24 extension — same v24 block Part B
/// created, no second version bump) and the `custom_wikis` table.
///
/// A downloaded item keeps its row even with no flag, tag or
/// note (a download does NOT count toward `isEmpty`); turning
/// the download off drops the stored content with it.
void main() {
  late AppDatabase sqlite;
  late StudioRepository studio;

  setUp(() async {
    sqlite = AppDatabase(NativeDatabase.memory());
    studio = StudioRepository(database: sqlite);
  });

  tearDown(() async {
    await sqlite.close();
  });

  test('schema is still v25, with the saved/content columns', () async {
    expect(sqlite.schemaVersion, 33);
    final List<Map<String, Object?>> columns = await sqlite
        .customSelect("SELECT name FROM pragma_table_info('feed_marks')")
        .get()
        .then((rows) => rows.map((row) => row.data).toList());
    expect(columns.map((row) => row['name']), contains('saved'));
    expect(columns.map((row) => row['name']), contains('content'));
    final List<Map<String, Object?>> tables = await sqlite
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'custom_wikis'",
        )
        .get()
        .then((rows) => rows.map((row) => row.data).toList());
    expect(tables.length, 1);
  });

  group('FeedMark saved + content', () {
    test('a saved-only mark is not empty and round-trips', () async {
      await studio.setFeedMarkFields(
        'https://example.com/article',
        saved: true,
        content: '<p>Downloaded body.</p>',
        title: 'Article',
        feedTitle: 'News feed',
      );
      final FeedMark? mark = await studio.getFeedMark(
        'https://example.com/article',
      );
      expect(mark, isNotNull);
      expect(mark!.saved, isTrue);
      expect(mark.content, '<p>Downloaded body.</p>');
      expect(mark.isEmpty, isFalse);
      expect(mark.toJson()['saved'], 1);
      expect(mark.toJson()['content'], '<p>Downloaded body.</p>');
      final FeedMark fromRow = FeedMark.fromRow(mark.toJson());
      expect(fromRow.saved, isTrue);
      expect(fromRow.content, '<p>Downloaded body.</p>');
    });

    test('listSavedFeedMarks lists downloads newest first', () async {
      await studio.setFeedMarkFields(
        'https://example.com/old',
        saved: true,
        content: 'old',
        title: 'Old',
      );
      await studio.setFeedMarkFields(
        'https://example.com/new',
        saved: true,
        content: 'new',
        title: 'New',
      );
      final List<FeedMark> saved = await studio.listSavedFeedMarks();
      expect(saved.map((mark) => mark.key), [
        'https://example.com/new',
        'https://example.com/old',
      ]);
    });

    test('un-downloading drops the stored content and the row', () async {
      await studio.setFeedMarkFields(
        'https://example.com/article',
        saved: true,
        content: '<p>Body.</p>',
        title: 'Article',
      );
      await studio.setFeedMarkFields(
        'https://example.com/article',
        saved: false,
      );
      expect(await studio.getFeedMark('https://example.com/article'), isNull);
    });

    test('un-downloading keeps the row when another flag remains', () async {
      await studio.setFeedMarkFields(
        'https://example.com/article',
        saved: true,
        content: '<p>Body.</p>',
        favorite: true,
        title: 'Article',
      );
      await studio.setFeedMarkFields(
        'https://example.com/article',
        saved: false,
      );
      final FeedMark? mark = await studio.getFeedMark(
        'https://example.com/article',
      );
      expect(mark, isNotNull);
      expect(mark!.saved, isFalse);
      expect(mark.content, isNull);
      expect(mark.favorite, isTrue);
    });

    test('a wiki download round-trips its blocks JSON', () async {
      const List<JournalBlock> blocks = [
        JournalBlock(
          type: JournalBlockType.heading,
          data: {'text': 'Title', 'level': 2},
        ),
        JournalBlock(type: JournalBlockType.text, data: {'text': 'Body text.'}),
      ];
      await studio.setFeedMarkFields(
        'https://en.wikifur.com/wiki/Wolf',
        saved: true,
        content: journalBlocksToJson(blocks),
        title: 'Wolf',
        feedTitle: 'WikiFur (English)',
      );
      final FeedMark? mark = await studio.getFeedMark(
        'https://en.wikifur.com/wiki/Wolf',
      );
      expect(mark, isNotNull);
      expect(journalBlocksFromJson(mark!.content), blocks);
    });
  });

  group('custom wikis', () {
    test('add, list and delete round-trip', () async {
      expect(await studio.allCustomWikis(), isEmpty);
      final CustomWiki added = await studio.addCustomWiki(
        name: 'My Wiki',
        apiUrl: 'https://example.com/w/api.php',
        articleUrl: 'https://example.com/wiki/',
      );
      expect(added.id, greaterThan(0));
      expect(added.asSite.id, 'custom:${added.id}');
      expect(added.asSite.apiUrl, 'https://example.com/w/api.php');
      final List<CustomWiki> listed = await studio.allCustomWikis();
      expect(listed.length, 1);
      expect(listed.single.name, 'My Wiki');
      await studio.deleteCustomWiki(added.id);
      expect(await studio.allCustomWikis(), isEmpty);
    });
  });
}
