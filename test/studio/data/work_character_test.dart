import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/data/source_character.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/work.dart';
import 'package:flutter_test/flutter_test.dart';

/// The work's requester contact + character fields (schema v20):
/// the mandatory-character rule for Fan Art / YCH types, the
/// repository round-trip for both character shapes, and the
/// migration — a row written before v20 reads as no contact, no
/// character.
///
/// Uses an in-memory database — `onCreate` runs the v20 SQL, so
/// this also proves the new columns exist on a fresh install.
void main() {
  group('StudioWork character rules', () {
    test('requiresCharacterForType: YCH and Fan Art, nothing else', () {
      for (final String type in [
        'YCH',
        'ych',
        'Animated YCH',
        'Fan Art',
        'fanart',
        'Fanart commission',
        // Contains 'fanart', so it IS a fan-art type.
        'Fanart-style illustration',
      ]) {
        expect(StudioWork.requiresCharacterForType(type), isTrue, reason: type);
      }
      for (final String? type in [
        null,
        '',
        'Bust',
        'Fullbody',
        'Commission',
        'Reference Sheet',
      ]) {
        expect(
          StudioWork.requiresCharacterForType(type),
          isFalse,
          reason: type ?? 'null',
        );
      }
    });

    test('hasCharacter + sourceCharacter follow the stored fields', () {
      expect(StudioWork(title: 'A').hasCharacter, isFalse);
      expect(StudioWork(title: 'A', characterId: 7).hasCharacter, isTrue);
      expect(
        StudioWork(
          title: 'A',
          characterTag: 'twilight sparkle',
          characterSource: 'derpibooru',
        ).hasCharacter,
        isTrue,
      );
      // A tag without a source is not a character.
      expect(
        StudioWork(title: 'A', characterTag: 'twilight sparkle').hasCharacter,
        isFalse,
      );
      expect(
        StudioWork(
          title: 'A',
          characterTag: 'twilight sparkle',
        ).sourceCharacter,
        isNull,
      );
      expect(
        StudioWork(
          title: 'A',
          characterTag: 'twilight_sparkle',
          characterSource: 'e621',
        ).sourceCharacter,
        const SourceCharacterRef(
          tag: 'twilight_sparkle',
          host: SourceCharacterHost.e621,
        ),
      );
      expect(
        StudioWork(
          title: 'A',
          characterTag: 'twilight_sparkle',
          characterSource: 'ponybooru',
        ).sourceCharacter,
        isNull,
      );
    });

    test('copyWith clearCharacter + clearRequesterContact null all three', () {
      final StudioWork work = StudioWork(
        title: 'A',
        requesterContactId: 3,
        characterId: 7,
        characterTag: 'twilight sparkle',
        characterSource: 'derpibooru',
      );
      final StudioWork cleared = work.copyWith(
        clearCharacter: true,
        clearRequesterContact: true,
      );
      expect(cleared.requesterContactId, isNull);
      expect(cleared.characterId, isNull);
      expect(cleared.characterTag, isNull);
      expect(cleared.characterSource, isNull);
      expect(cleared.hasCharacter, isFalse);
    });
  });

  group('StudioWork requester + character persistence (schema v20)', () {
    late AppDatabase database;
    late StudioRepository repository;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      repository = StudioRepository(database: database);
    });

    tearDown(() => database.close());

    test('the v20 columns exist on a fresh install', () async {
      final List<QueryRow> rows = await database
          .customSelect(
            "SELECT name FROM pragma_table_info('studio_works_table')",
          )
          .get();
      final Set<String> columns = rows
          .map((row) => row.read<String>('name'))
          .toSet();
      expect(
        columns,
        containsAll([
          'requester_contact_id',
          'character_id',
          'character_tag',
          'character_source',
        ]),
      );
    });

    test('insert + get round-trips the contact id and both shapes', () async {
      final int galleryId = await repository.insertWork(
        StudioWork(
          title: 'Gallery work',
          requester: 'Juno',
          requesterContactId: 42,
          characterId: 7,
        ),
      );
      final int sourceId = await repository.insertWork(
        StudioWork(
          title: 'Source work',
          characterTag: 'twilight_sparkle',
          characterSource: 'e621',
        ),
      );
      final StudioWork gallery = (await repository.getWork(galleryId))!;
      expect(gallery.requester, 'Juno');
      expect(gallery.requesterContactId, 42);
      expect(gallery.characterId, 7);
      expect(gallery.hasCharacter, isTrue);
      final StudioWork source = (await repository.getWork(sourceId))!;
      expect(source.characterId, isNull);
      expect(
        source.sourceCharacter,
        const SourceCharacterRef(
          tag: 'twilight_sparkle',
          host: SourceCharacterHost.e621,
        ),
      );
      // updateWork writes the columns too.
      await repository.updateWork(gallery.copyWith(clearCharacter: true));
      expect((await repository.getWork(galleryId))!.hasCharacter, isFalse);
    });

    test(
      'a row written before v20 reads as no contact, no character',
      () async {
        await database.customStatement(
          'INSERT INTO studio_works_table (title, kind, requester, '
          'description, tags, urgency, technique, status, '
          'published_urls, created_at, updated_at) VALUES '
          "('Old work', 'request', 'Somebody', '', '[]', 'medium', '', "
          "'pending', '[]', '2026-01-01T00:00:00.000', "
          "'2026-01-01T00:00:00.000')",
        );
        final List<StudioWork> works = await repository.allWorks();
        expect(works, hasLength(1));
        final StudioWork old = works.single;
        expect(old.title, 'Old work');
        expect(old.requester, 'Somebody');
        expect(old.requesterContactId, isNull);
        expect(old.characterId, isNull);
        expect(old.characterTag, isNull);
        expect(old.characterSource, isNull);
        expect(old.hasCharacter, isFalse);
        expect(old.requiresCharacter, isFalse);
      },
    );
  });
}
