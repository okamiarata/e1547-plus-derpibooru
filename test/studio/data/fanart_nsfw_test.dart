import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Round 22 FanArts + NSFW flag: the fourth published-work kind,
/// the `nsfw` flag on marks and manual entries, the
/// mark-beats-rating precedence, the hide-NSFW predicate, and the
/// schema v13 → v14 migration on a real in-memory database.
void main() {
  group('PublishedWorkKind fanArt', () {
    test('fanArt round-trips and sits after artTrade', () {
      expect(PublishedWorkKind.fromName('fanArt'), PublishedWorkKind.fanArt);
      expect(PublishedWorkKind.fanArt.label, 'Fan Art');
      expect(PublishedWorkKind.values, [
        PublishedWorkKind.commission,
        PublishedWorkKind.artwork,
        PublishedWorkKind.artTrade,
        PublishedWorkKind.fanArt,
        PublishedWorkKind.ych,
      ]);
      final ManualPublishedWork manual = ManualPublishedWork(
        host: 'derpibooru.org',
        postId: 7,
        kind: PublishedWorkKind.fanArt,
        title: 'Twilight fan art',
        url: 'https://derpibooru.org/images/7',
        nsfw: true,
      );
      final ManualPublishedWork restored = ManualPublishedWork.fromRow(
        manual.toJson(),
      );
      expect(restored.kind, PublishedWorkKind.fanArt);
      expect(restored.nsfw, isTrue);
    });
  });

  group('PublishedWorkMark nsfw', () {
    test('the flag round-trips through the row', () {
      final PublishedWorkMark mark = PublishedWorkMark(
        host: 'e621.net',
        postId: 1,
        kind: PublishedWorkKind.fanArt,
        nsfw: true,
      );
      final PublishedWorkMark restored = PublishedWorkMark.fromRow(
        mark.toJson(),
      );
      expect(restored.kind, PublishedWorkKind.fanArt);
      expect(restored.nsfw, isTrue);
      expect(restored.host, 'e621.net');
      expect(restored.postId, 1);
      expect(
        PublishedWorkMark.fromRow(mark.copyWith(nsfw: false).toJson()).nsfw,
        isFalse,
      );
    });

    test('a legacy row without the nsfw column reads as SFW', () {
      final PublishedWorkMark restored = PublishedWorkMark.fromRow({
        'host': 'e621.net',
        'post_id': 2,
        'kind': 'artwork',
        'marked_at': '2026-12-03T00:00:00.000',
      });
      expect(restored.nsfw, isFalse);
      expect(
        ManualPublishedWork.fromRow({
          'title': 'Legacy',
          'kind': 'commission',
        }).nsfw,
        isFalse,
      );
    });
  });

  group('effectivePublishedNsfw', () {
    test('a stored mark beats the rating either way', () {
      // Explicit post the user marked SFW shows as SFW.
      expect(
        effectivePublishedNsfw(
          mark: PublishedWorkMark(
            host: 'e621.net',
            postId: 1,
            kind: PublishedWorkKind.artwork,
          ),
          rating: Rating.e,
        ),
        isFalse,
      );
      // Safe post the user marked NSFW shows as NSFW.
      expect(
        effectivePublishedNsfw(
          mark: PublishedWorkMark(
            host: 'e621.net',
            postId: 2,
            kind: PublishedWorkKind.artwork,
            nsfw: true,
          ),
          rating: Rating.s,
        ),
        isTrue,
      );
    });

    test('with no mark the rating decides', () {
      expect(effectivePublishedNsfw(rating: Rating.s), isFalse);
      expect(effectivePublishedNsfw(rating: Rating.q), isTrue);
      expect(effectivePublishedNsfw(rating: Rating.e), isTrue);
    });
  });

  group('publishedWorkShown', () {
    test('hiding only removes NSFW works', () {
      expect(publishedWorkShown(hideNsfw: false, isNsfw: true), isTrue);
      expect(publishedWorkShown(hideNsfw: false, isNsfw: false), isTrue);
      expect(publishedWorkShown(hideNsfw: true, isNsfw: false), isTrue);
      expect(publishedWorkShown(hideNsfw: true, isNsfw: true), isFalse);
    });
  });

  group('StudioRepository nsfw', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('fanart-nsfw');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (MethodCall call) async {
              if (call.method == 'getApplicationSupportDirectory') {
                return supportDir.path;
              }
              return null;
            },
          );
    });

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = StudioRepository(database: sqlite);
    });

    tearDown(() async {
      await sqlite.close();
    });

    tearDownAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      await supportDir.delete(recursive: true);
    });

    test('setMark stores the flag and re-marking keeps it', () async {
      await repository.setMark(
        'e621.net',
        1,
        PublishedWorkKind.fanArt,
        nsfw: true,
      );
      expect((await repository.getMark('e621.net', 1))?.nsfw, isTrue);
      expect(
        (await repository.getMark('e621.net', 1))?.kind,
        PublishedWorkKind.fanArt,
      );

      // Re-marking without a flag keeps the stored one.
      await repository.setMark('e621.net', 1, PublishedWorkKind.commission);
      final PublishedWorkMark? kept = await repository.getMark('e621.net', 1);
      expect(kept?.nsfw, isTrue);
      expect(kept?.kind, PublishedWorkKind.commission);

      // Passing the flag explicitly overrides it.
      await repository.setMark(
        'e621.net',
        1,
        PublishedWorkKind.commission,
        nsfw: false,
      );
      expect((await repository.getMark('e621.net', 1))?.nsfw, isFalse);
    });

    test('setMarkNsfw flips the flag without changing the kind', () async {
      await repository.setMark('derpibooru.org', 5, PublishedWorkKind.artwork);
      await repository.setMarkNsfw('derpibooru.org', 5, true);
      final PublishedWorkMark? flagged = await repository.getMark(
        'derpibooru.org',
        5,
      );
      expect(flagged?.nsfw, isTrue);
      expect(flagged?.kind, PublishedWorkKind.artwork);

      await repository.setMarkNsfw('derpibooru.org', 5, false);
      expect((await repository.getMark('derpibooru.org', 5))?.nsfw, isFalse);
      expect(
        (await repository.getMark('derpibooru.org', 5))?.kind,
        PublishedWorkKind.artwork,
      );
    });

    test('setMarkNsfw is a no-op without a mark', () async {
      await repository.setMarkNsfw('e621.net', 99, true);
      expect(await repository.getMark('e621.net', 99), isNull);
    });

    test(
      'allMarkDetails carries flags, allMarks still returns kinds',
      () async {
        await repository.setMark(
          'e621.net',
          1,
          PublishedWorkKind.fanArt,
          nsfw: true,
        );
        await repository.setMark('e621.net', 2, PublishedWorkKind.artwork);
        final Map<int, PublishedWorkMark> details = await repository
            .allMarkDetails('e621.net');
        expect(details[1]?.nsfw, isTrue);
        expect(details[1]?.kind, PublishedWorkKind.fanArt);
        expect(details[2]?.nsfw, isFalse);
        expect(await repository.allMarks('e621.net'), {
          1: PublishedWorkKind.fanArt,
          2: PublishedWorkKind.artwork,
        });
      },
    );

    test('manual entries keep their flag across insert and update', () async {
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(
          host: 'furaffinity.net',
          postId: 10,
          kind: PublishedWorkKind.fanArt,
          title: 'Fan art',
          url: 'https://furaffinity.net/view/10',
          nsfw: true,
        ),
      );
      expect((await repository.getManualPublished(id))?.nsfw, isTrue);
      expect(
        (await repository.getManualPublished(id))?.kind,
        PublishedWorkKind.fanArt,
      );
      await repository.updateManualPublished(
        (await repository.getManualPublished(id))!.copyWith(nsfw: false),
      );
      final ManualPublishedWork? flipped = await repository.getManualPublished(
        id,
      );
      expect(flipped?.nsfw, isFalse);
      expect(flipped?.kind, PublishedWorkKind.fanArt);
    });
  });

  group('schema v14 migration', () {
    test('a fresh in-memory database has the nsfw columns', () async {
      final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
      addTearDown(sqlite.close);
      expect(sqlite.schemaVersion, 24);
      final List<QueryRow> markColumns = await sqlite
          .customSelect('PRAGMA table_info(studio_published_table)')
          .get();
      expect(
        markColumns.map((row) => row.read<String>('name')),
        contains('nsfw'),
      );
      final List<QueryRow> manualColumns = await sqlite
          .customSelect('PRAGMA table_info(studio_manual_published_table)')
          .get();
      expect(
        manualColumns.map((row) => row.read<String>('name')),
        contains('nsfw'),
      );
    });

    test(
      'the v14 SQL upgrades a v13-shaped database, old rows stay SFW',
      () async {
        // A database built from the v13 SQL only, then upgraded with
        // the v14 SQL — the same statements onUpgrade runs for
        // `from < 14`.
        final QueryExecutor executor = NativeDatabase.memory();
        addTearDown(executor.close);
        await executor.ensureOpen(_MigrationTestUserV13());
        await executor.runCustom(studioTablesSql);
        await executor.runCustom(studioTablesV12Sql);
        await executor.runCustom(studioTablesV13Sql);
        await executor.runCustom(
          'INSERT INTO studio_published_table '
          '(host, post_id, kind, marked_at) '
          "VALUES ('e621.net', 1, 'fanArt', '2026-12-03T00:00:00.000')",
        );
        await executor.runCustom(
          'INSERT INTO studio_manual_published_table '
          '(host, post_id, kind, title, url, created_at) '
          "VALUES ('e621.net', 2, 'artwork', 'Old', "
          "'https://e621.net/posts/2', '2026-12-03T00:00:00.000')",
        );
        await executor.runCustom(studioTablesV14Sql);
        final List<Map<String, Object?>> markColumns = await executor.runSelect(
          'PRAGMA table_info(studio_published_table)',
          [],
        );
        expect(markColumns.map((row) => row['name']), contains('nsfw'));
        final List<Map<String, Object?>> manualColumns = await executor
            .runSelect('PRAGMA table_info(studio_manual_published_table)', []);
        expect(manualColumns.map((row) => row['name']), contains('nsfw'));
        // Pre-existing rows default to 0 = SFW.
        final List<Map<String, Object?>> marks = await executor.runSelect(
          'SELECT nsfw FROM studio_published_table',
          [],
        );
        expect(marks.single['nsfw'], 0);
        final List<Map<String, Object?>> manual = await executor.runSelect(
          'SELECT nsfw FROM studio_manual_published_table',
          [],
        );
        expect(manual.single['nsfw'], 0);
        // And the new columns accept NSFW rows.
        await executor.runCustom(
          'UPDATE studio_published_table SET nsfw = 1 WHERE post_id = 1',
        );
        final List<Map<String, Object?>> flagged = await executor.runSelect(
          'SELECT nsfw FROM studio_published_table WHERE post_id = 1',
          [],
        );
        expect(flagged.single['nsfw'], 1);
      },
    );
  });
}

/// Minimal [QueryExecutorUser] so a bare executor can be opened
/// for the v13 → v14 upgrade test above.
class _MigrationTestUserV13 extends QueryExecutorUser {
  @override
  int get schemaVersion => 13;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}
