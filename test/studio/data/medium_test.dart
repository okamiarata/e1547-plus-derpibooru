import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Round 22 medium: everything in the creator sections can be
/// categorized Digital / Tradicional / Mixed Media
/// (`StudioMedium`, stored by enum name, nullable = unset) —
/// published-post marks, manually recorded works, works
/// (requests/projects) and references — plus the medium filter
/// chips (`studioMediumMatches`, `filterReferences`) and the
/// schema v14 → v15 migration on a real in-memory database.
void main() {
  group('StudioMedium', () {
    test('round-trips by name, in order, with the Spanish labels', () {
      expect(StudioMedium.values, [
        StudioMedium.digital,
        StudioMedium.traditional,
        StudioMedium.mixed,
      ]);
      for (final StudioMedium medium in StudioMedium.values) {
        expect(StudioMedium.fromName(medium.name), medium);
      }
      expect(StudioMedium.digital.label, 'Digital');
      expect(StudioMedium.traditional.label, 'Tradicional');
      expect(StudioMedium.mixed.label, 'Mixed Media');
    });

    test('unknown, empty and null names read as unset', () {
      expect(StudioMedium.fromName('mixed-media'), isNull);
      expect(StudioMedium.fromName(''), isNull);
      expect(StudioMedium.fromName(null), isNull);
      // The template medium is a different enum (no mixed) and
      // must not parse as a studio medium.
      expect(StudioMedium.fromName('digital'), StudioMedium.digital);
    });
  });

  group('studioMediumMatches', () {
    test('All shows everything, a chip shows only that medium', () {
      for (final StudioMedium? value in [
        null,
        StudioMedium.digital,
        StudioMedium.traditional,
        StudioMedium.mixed,
      ]) {
        expect(studioMediumMatches(null, value), isTrue);
      }
      expect(
        studioMediumMatches(StudioMedium.digital, StudioMedium.digital),
        isTrue,
      );
      expect(
        studioMediumMatches(StudioMedium.digital, StudioMedium.traditional),
        isFalse,
      );
      expect(
        studioMediumMatches(StudioMedium.digital, StudioMedium.mixed),
        isFalse,
      );
      // Unset works appear under All only.
      expect(studioMediumMatches(StudioMedium.mixed, null), isFalse);
      expect(studioMediumMatches(StudioMedium.traditional, null), isFalse);
    });
  });

  group('medium on the models', () {
    test('a mark round-trips its medium and clears it', () {
      final PublishedWorkMark mark = PublishedWorkMark(
        host: 'e621.net',
        postId: 1,
        kind: PublishedWorkKind.fanArt,
        medium: StudioMedium.traditional,
      );
      final PublishedWorkMark restored = PublishedWorkMark.fromRow(
        mark.toJson(),
      );
      expect(restored.medium, StudioMedium.traditional);
      expect(restored.kind, PublishedWorkKind.fanArt);
      expect(
        PublishedWorkMark.fromRow(
          mark.copyWith(clearMedium: true).toJson(),
        ).medium,
        isNull,
      );
      expect(
        mark.copyWith(medium: StudioMedium.mixed).medium,
        StudioMedium.mixed,
      );
    });

    test('a manual entry round-trips its medium', () {
      final ManualPublishedWork manual = ManualPublishedWork(
        host: 'derpibooru.org',
        postId: 7,
        title: 'Traditional piece',
        url: 'https://derpibooru.org/images/7',
        medium: StudioMedium.traditional,
      );
      final ManualPublishedWork restored = ManualPublishedWork.fromRow(
        manual.toJson(),
      );
      expect(restored.medium, StudioMedium.traditional);
      expect(
        ManualPublishedWork.fromRow(
          manual.copyWith(medium: StudioMedium.digital).toJson(),
        ).medium,
        StudioMedium.digital,
      );
    });

    test('a work round-trips its medium next to its technique', () {
      final StudioWork work = StudioWork(
        title: 'Mixed piece',
        technique: 'acuarela y Clip Studio Paint',
        medium: StudioMedium.mixed,
      );
      final StudioWork restored = StudioWork.fromRow(work.toJson());
      expect(restored.medium, StudioMedium.mixed);
      // Medium complements technique, it does not replace it.
      expect(restored.technique, 'acuarela y Clip Studio Paint');
      expect(
        StudioWork.fromRow(work.copyWith(clearMedium: true).toJson()).medium,
        isNull,
      );
    });

    test('a reference round-trips its medium', () {
      final StudioReference reference = StudioReference(
        title: 'Digital ref',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/ref.png',
        medium: StudioMedium.digital,
      );
      final StudioReference restored = StudioReference.fromRow(
        reference.toJson(),
      );
      expect(restored.medium, StudioMedium.digital);
      expect(
        StudioReference.fromRow(
          reference.copyWith(clearMedium: true).toJson(),
        ).medium,
        isNull,
      );
    });

    test('legacy rows without the medium column read as unset', () {
      expect(
        PublishedWorkMark.fromRow({
          'host': 'e621.net',
          'post_id': 2,
          'kind': 'artwork',
          'marked_at': '2026-12-03T00:00:00.000',
        }).medium,
        isNull,
      );
      expect(ManualPublishedWork.fromRow({'title': 'Legacy'}).medium, isNull);
      expect(StudioWork.fromRow({'title': 'Legacy'}).medium, isNull);
      expect(StudioReference.fromRow({'title': 'Legacy'}).medium, isNull);
    });
  });

  group('filterReferences with medium', () {
    final List<StudioReference> references = [
      StudioReference(
        title: 'Digital',
        kind: StudioReferenceKind.file,
        medium: StudioMedium.digital,
      ),
      StudioReference(title: 'Traditional', medium: StudioMedium.traditional),
      StudioReference(title: 'Unset', kind: StudioReferenceKind.video),
    ];

    test('All keeps everything, a chip keeps only that medium', () {
      expect(filterReferences(references).length, 3);
      final List<StudioReference> digital = filterReferences(
        references,
        medium: StudioMedium.digital,
      );
      expect(digital.map((reference) => reference.title), ['Digital']);
      expect(filterReferences(references, medium: StudioMedium.mixed), isEmpty);
      // Unset references show under All only.
      expect(
        filterReferences(
          references,
          medium: StudioMedium.traditional,
        ).map((reference) => reference.title),
        ['Traditional'],
      );
    });

    test('the medium filter combines with the query', () {
      expect(
        filterReferences(
          references,
          medium: StudioMedium.digital,
          query: 'traditional',
        ),
        isEmpty,
      );
      expect(
        filterReferences(
          references,
          query: 'traditional',
        ).map((reference) => reference.title),
        ['Traditional'],
      );
    });
  });

  group('StudioRepository medium', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('medium');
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

    test('setMark stores the medium and re-marking keeps it', () async {
      await repository.setMark(
        'e621.net',
        1,
        PublishedWorkKind.fanArt,
        medium: StudioMedium.mixed,
      );
      final PublishedWorkMark? marked = await repository.getMark('e621.net', 1);
      expect(marked?.medium, StudioMedium.mixed);
      expect(marked?.kind, PublishedWorkKind.fanArt);

      // Re-marking without a medium keeps the stored one.
      await repository.setMark('e621.net', 1, PublishedWorkKind.commission);
      final PublishedWorkMark? kept = await repository.getMark('e621.net', 1);
      expect(kept?.medium, StudioMedium.mixed);
      expect(kept?.kind, PublishedWorkKind.commission);

      // Passing a medium explicitly overrides it.
      await repository.setMark(
        'e621.net',
        1,
        PublishedWorkKind.commission,
        medium: StudioMedium.digital,
      );
      expect(
        (await repository.getMark('e621.net', 1))?.medium,
        StudioMedium.digital,
      );
    });

    test('setMarkMedium sets, clears and is a no-op without a mark', () async {
      await repository.setMark('derpibooru.org', 5, PublishedWorkKind.artwork);
      expect((await repository.getMark('derpibooru.org', 5))?.medium, isNull);
      await repository.setMarkMedium(
        'derpibooru.org',
        5,
        StudioMedium.traditional,
      );
      final PublishedWorkMark? set = await repository.getMark(
        'derpibooru.org',
        5,
      );
      expect(set?.medium, StudioMedium.traditional);
      expect(set?.kind, PublishedWorkKind.artwork);

      await repository.setMarkMedium('derpibooru.org', 5, null);
      expect((await repository.getMark('derpibooru.org', 5))?.medium, isNull);
      expect(
        (await repository.getMark('derpibooru.org', 5))?.kind,
        PublishedWorkKind.artwork,
      );

      await repository.setMarkMedium('e621.net', 99, StudioMedium.digital);
      expect(await repository.getMark('e621.net', 99), isNull);
    });

    test('allMarkDetails carries the medium', () async {
      await repository.setMark(
        'e621.net',
        1,
        PublishedWorkKind.fanArt,
        medium: StudioMedium.mixed,
      );
      await repository.setMark('e621.net', 2, PublishedWorkKind.artwork);
      final Map<int, PublishedWorkMark> details = await repository
          .allMarkDetails('e621.net');
      expect(details[1]?.medium, StudioMedium.mixed);
      expect(details[2]?.medium, isNull);
    });

    test('manual entries keep their medium across insert and update', () async {
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(
          host: 'furaffinity.net',
          postId: 10,
          kind: PublishedWorkKind.fanArt,
          title: 'Fan art',
          url: 'https://furaffinity.net/view/10',
          medium: StudioMedium.traditional,
        ),
      );
      expect(
        (await repository.getManualPublished(id))?.medium,
        StudioMedium.traditional,
      );
      await repository.updateManualPublished(
        (await repository.getManualPublished(
          id,
        ))!.copyWith(medium: StudioMedium.digital),
      );
      expect(
        (await repository.getManualPublished(id))?.medium,
        StudioMedium.digital,
      );
      await repository.updateManualPublished(
        (await repository.getManualPublished(id))!.copyWith(clearMedium: true),
      );
      expect((await repository.getManualPublished(id))?.medium, isNull);
    });

    test('works keep their medium across insert and update', () async {
      final int id = await repository.insertWork(
        StudioWork(
          title: 'Request',
          technique: 'acuarela',
          medium: StudioMedium.traditional,
        ),
      );
      final StudioWork? stored = await repository.getWork(id);
      expect(stored?.medium, StudioMedium.traditional);
      expect(stored?.technique, 'acuarela');
      // updateWork writes the column too — including clearing it.
      await repository.updateWork(
        StudioWork(
          id: id,
          title: 'Request',
          technique: 'acuarela',
          medium: StudioMedium.mixed,
          createdAt: stored!.createdAt,
          updatedAt: stored.updatedAt,
        ),
      );
      expect((await repository.getWork(id))?.medium, StudioMedium.mixed);
      await repository.updateWork(
        StudioWork(
          id: id,
          title: 'Request',
          technique: 'acuarela',
          createdAt: stored.createdAt,
          updatedAt: stored.updatedAt,
        ),
      );
      expect((await repository.getWork(id))?.medium, isNull);
    });

    test('references keep their medium across insert and update', () async {
      final int id = await repository.insertReference(
        StudioReference(
          title: 'Ref',
          kind: StudioReferenceKind.video,
          path: 'https://example.com/video.mp4',
          medium: StudioMedium.digital,
        ),
      );
      expect((await repository.getReference(id))?.medium, StudioMedium.digital);
      await repository.updateReference(
        (await repository.getReference(
          id,
        ))!.copyWith(medium: StudioMedium.mixed),
      );
      expect((await repository.getReference(id))?.medium, StudioMedium.mixed);
    });
  });

  group('schema v15 migration', () {
    test('a fresh in-memory database has the medium columns', () async {
      final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
      addTearDown(sqlite.close);
      expect(sqlite.schemaVersion, 26);
      for (final String table in [
        'studio_published_table',
        'studio_manual_published_table',
        'studio_works_table',
        'studio_references_table',
      ]) {
        final List<QueryRow> columns = await sqlite
            .customSelect('PRAGMA table_info($table)')
            .get();
        expect(
          columns.map((row) => row.read<String>('name')),
          contains('medium'),
          reason: table,
        );
      }
    });

    test(
      'the v15 SQL upgrades a v14-shaped database, old rows stay unset',
      () async {
        // A database built from the v14 SQL only, then upgraded
        // with the v15 SQL — the same statements onUpgrade runs
        // for `from < 15`.
        final QueryExecutor executor = NativeDatabase.memory();
        addTearDown(executor.close);
        await executor.ensureOpen(_MigrationTestUserV14());
        await executor.runCustom(studioTablesSql);
        await executor.runCustom(studioTablesV12Sql);
        await executor.runCustom(studioTablesV13Sql);
        await executor.runCustom(studioTablesV14Sql);
        await executor.runCustom(
          'INSERT INTO studio_published_table '
          '(host, post_id, kind, marked_at, nsfw) '
          "VALUES ('e621.net', 1, 'fanArt', '2026-12-03T00:00:00.000', 0)",
        );
        await executor.runCustom(
          'INSERT INTO studio_manual_published_table '
          '(host, post_id, kind, nsfw, title, url, created_at) '
          "VALUES ('e621.net', 2, 'artwork', 0, 'Old', "
          "'https://e621.net/posts/2', '2026-12-03T00:00:00.000')",
        );
        await executor.runCustom(
          'INSERT INTO studio_works_table '
          '(title, kind, tags, urgency, technique, status, '
          'created_at, updated_at) '
          "VALUES ('Old work', 'request', '[]', 'medium', 'acuarela', "
          "'pending', '2026-12-03T00:00:00.000', '2026-12-03T00:00:00.000')",
        );
        await executor.runCustom(
          'INSERT INTO studio_references_table '
          '(title, kind, path, created_at) '
          "VALUES ('Old ref', 'link', 'https://example.com', "
          "'2026-12-03T00:00:00.000')",
        );
        await executor.runCustom(studioTablesV15Sql);
        for (final String table in [
          'studio_published_table',
          'studio_manual_published_table',
          'studio_works_table',
          'studio_references_table',
        ]) {
          final List<Map<String, Object?>> columns = await executor.runSelect(
            'PRAGMA table_info($table)',
            [],
          );
          expect(
            columns.map((row) => row['name']),
            contains('medium'),
            reason: table,
          );
        }
        // Pre-existing rows read as unset (NULL).
        for (final String query in [
          'SELECT medium FROM studio_published_table',
          'SELECT medium FROM studio_manual_published_table',
          'SELECT medium FROM studio_works_table',
          'SELECT medium FROM studio_references_table',
        ]) {
          final List<Map<String, Object?>> rows = await executor.runSelect(
            query,
            [],
          );
          expect(rows.single['medium'], isNull, reason: query);
        }
        // And the new columns accept a medium.
        await executor.runCustom(
          "UPDATE studio_works_table SET medium = 'mixed' WHERE id = 1",
        );
        final List<Map<String, Object?>> updated = await executor.runSelect(
          'SELECT medium FROM studio_works_table WHERE id = 1',
          [],
        );
        expect(updated.single['medium'], 'mixed');
      },
    );
  });
}

/// Minimal [QueryExecutorUser] so a bare executor can be opened
/// for the v14 → v15 upgrade test above.
class _MigrationTestUserV14 extends QueryExecutorUser {
  @override
  int get schemaVersion => 14;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}
