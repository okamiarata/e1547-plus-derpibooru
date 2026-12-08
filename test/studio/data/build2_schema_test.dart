import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// The build-2 data layer (schema v23): story and chapter
/// covers, story tags, the feed category of stories and
/// journals, and the modification-date rules the feed orders
/// by (an edit keeps the creation date; a chapter or cast
/// change bumps the story's updated date).
///
/// The migration test builds a v22-shaped file (a bare
/// [GeneratedDatabase] with schemaVersion 22, so no v23 DDL
/// runs on it), then reopens it with [AppDatabase].
void main() {
  group('schema v23 fresh create', () {
    late AppDatabase sqlite;
    late CharacterRepository characters;
    late StudioRepository studio;

    setUp(() async {
      sqlite = AppDatabase(NativeDatabase.memory());
      characters = CharacterRepository(database: sqlite);
      studio = StudioRepository(database: sqlite);
    });

    tearDown(() async {
      await sqlite.close();
    });

    test('schemaVersion is 30', () async {
      expect(sqlite.schemaVersion, 31);
    });

    test('a story round-trips its cover, tags and category', () async {
      final int id = await characters.insertStory(
        CharacterStory(
          title: 'Covered story',
          cover: NoteImage.url('https://example.com/cover.png'),
          tags: ['sun', 'moon'],
          category: FeedCategory.music,
        ),
      );
      final CharacterStory story = (await characters.getStory(id))!;
      expect(story.cover?.kind, 'url');
      expect(story.cover?.value, 'https://example.com/cover.png');
      expect(story.tags, ['sun', 'moon']);
      expect(story.category, FeedCategory.music);
      // A story without them reads the defaults.
      final int plainId = await characters.insertStory(
        CharacterStory(title: 'Plain story'),
      );
      final CharacterStory plain = (await characters.getStory(plainId))!;
      expect(plain.cover, isNull);
      expect(plain.tags, isEmpty);
      expect(plain.category, FeedCategory.general);
    });

    test('a chapter round-trips its cover', () async {
      final int storyId = await characters.insertStory(
        CharacterStory(title: 'Covered chapters'),
      );
      final int chapterId = await characters.insertChapter(
        CharacterChapter(
          storyId: storyId,
          title: 'One',
          cover: NoteImage.post('https://derpibooru.org/images/1'),
        ),
      );
      final CharacterChapter chapter = (await characters.chaptersForStory(
        storyId,
      )).single;
      expect(chapter.id, chapterId);
      expect(chapter.cover?.kind, 'post');
      expect(chapter.cover?.value, 'https://derpibooru.org/images/1');
      // Clearing the cover writes null, not the old value.
      await characters.updateChapter(chapter.copyWith(clearCover: true));
      final CharacterChapter cleared = (await characters.chaptersForStory(
        storyId,
      )).single;
      expect(cleared.cover, isNull);
    });

    test('a journal round-trips its category', () async {
      final int id = await studio.insertNote(
        StudioNote(
          title: 'Music journal',
          type: StudioNoteType.journal,
          category: FeedCategory.music,
        ),
      );
      final StudioNote note = (await studio.allNotes()).singleWhere(
        (n) => n.id == id,
      );
      expect(note.category, FeedCategory.music);
      final int plainId = await studio.insertNote(
        StudioNote(title: 'Plain journal', type: StudioNoteType.journal),
      );
      final StudioNote plain = (await studio.allNotes()).singleWhere(
        (n) => n.id == plainId,
      );
      expect(plain.category, FeedCategory.general);
    });

    test('updateStory keeps createdAt and bumps updatedAt', () async {
      final int id = await characters.insertStory(
        CharacterStory(title: 'Dated story'),
      );
      // Age the row in place: an edit must keep the original
      // creation date and move only the modification date.
      await sqlite.customStatement(
        'UPDATE character_stories_table SET created_at = '
        "'2020-01-02T03:04:05.000', updated_at = "
        "'2020-01-02T03:04:05.000' WHERE id = ?",
        [id],
      );
      final CharacterStory aged = (await characters.getStory(id))!;
      expect(aged.createdAt, DateTime(2020, 1, 2, 3, 4, 5));
      await characters.updateStory(aged.copyWith(title: 'Dated story (ed.)'));
      final CharacterStory edited = (await characters.getStory(id))!;
      expect(edited.title, 'Dated story (ed.)');
      expect(edited.createdAt, DateTime(2020, 1, 2, 3, 4, 5));
      expect(edited.updatedAt.isAfter(DateTime(2020, 1, 2, 3, 4, 5)), isTrue);
    });

    test('updateChapter keeps createdAt and bumps updatedAt', () async {
      final int storyId = await characters.insertStory(
        CharacterStory(title: 'Dated chapters'),
      );
      final int chapterId = await characters.insertChapter(
        CharacterChapter(storyId: storyId, title: 'One', body: 'Old.'),
      );
      await sqlite.customStatement(
        'UPDATE character_chapters_table SET created_at = '
        "'2020-01-02T03:04:05.000', updated_at = "
        "'2020-01-02T03:04:05.000' WHERE id = ?",
        [chapterId],
      );
      final CharacterChapter aged = (await characters.chaptersForStory(
        storyId,
      )).single;
      await characters.updateChapter(aged.copyWith(body: 'New.'));
      final CharacterChapter edited = (await characters.chaptersForStory(
        storyId,
      )).single;
      expect(edited.body, 'New.');
      expect(edited.createdAt, DateTime(2020, 1, 2, 3, 4, 5));
      expect(edited.updatedAt.isAfter(DateTime(2020, 1, 2, 3, 4, 5)), isTrue);
    });

    test('a chapter edit bumps the story updated date', () async {
      final int storyId = await characters.insertStory(
        CharacterStory(title: 'Touched story'),
      );
      await sqlite.customStatement(
        'UPDATE character_stories_table SET updated_at = '
        "'2020-01-02T03:04:05.000' WHERE id = ?",
        [storyId],
      );
      await characters.insertChapter(
        CharacterChapter(storyId: storyId, title: 'One', body: 'New.'),
      );
      final CharacterStory touched = (await characters.getStory(storyId))!;
      expect(touched.updatedAt.isAfter(DateTime(2020, 1, 2, 3, 4, 5)), isTrue);
    });

    test('a cast change bumps the story updated date', () async {
      final int storyId = await characters.insertStory(
        CharacterStory(title: 'Cast story'),
      );
      final int characterId = await characters.insert(
        StudioCharacter(name: 'Cast Member'),
      );
      await sqlite.customStatement(
        'UPDATE character_stories_table SET updated_at = '
        "'2020-01-02T03:04:05.000' WHERE id = ?",
        [storyId],
      );
      await characters.addToCast(storyId, characterId);
      final CharacterStory touched = (await characters.getStory(storyId))!;
      expect(touched.updatedAt.isAfter(DateTime(2020, 1, 2, 3, 4, 5)), isTrue);
      await sqlite.customStatement(
        'UPDATE character_stories_table SET updated_at = '
        "'2020-01-02T03:04:05.000' WHERE id = ?",
        [storyId],
      );
      await characters.removeFromCast(storyId, characterId);
      final CharacterStory touchedAgain = (await characters.getStory(storyId))!;
      expect(
        touchedAgain.updatedAt.isAfter(DateTime(2020, 1, 2, 3, 4, 5)),
        isTrue,
      );
    });
  });

  group('migration v22 -> v23', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('build2_migration_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('existing rows survive with the new defaults', () async {
      final File file = File('${tempDir.path}/v22.db');
      // Build a v22-shaped database: a bare GeneratedDatabase
      // with schemaVersion 22 runs no v23 DDL on it.
      final _V22Database v22 = _V22Database(NativeDatabase(file));
      await v22.customStatement(_v22TablesSql);
      await v22.customStatement('''
        INSERT INTO character_stories_table (title, synopsis,
        finished, nsfw, kind, created_at, updated_at) VALUES
        ('Old story', '', 0, 0, 'story', '2026-11-01T00:00:00.000',
        '2026-11-01T00:00:00.000')
      ''');
      await v22.customStatement('''
        INSERT INTO character_chapters_table (story_id, title, body,
        blocks, position, created_at, updated_at) VALUES (1, 'One',
        'It began.', '[]', 0, '2026-11-01T00:00:00.000',
        '2026-11-01T00:00:00.000')
      ''');
      await v22.customStatement('''
        INSERT INTO studio_notes_table (title, body, type, tags,
        images, blocks, links, subtitle, hero_image, hero_mode,
        created_at, updated_at) VALUES ('Old journal', 'Keep me.',
        'journal', '[]', '[]', '[]', '[]', NULL, NULL, NULL,
        '2026-11-01T00:00:00.000', '2026-11-01T00:00:00.000')
      ''');
      await v22.close();

      // Reopen with the app database: the 22 -> 23 upgrade runs.
      final AppDatabase sqlite = AppDatabase(NativeDatabase(file));
      expect(sqlite.schemaVersion, 31);
      final CharacterRepository characters = CharacterRepository(
        database: sqlite,
      );
      final StudioRepository studio = StudioRepository(database: sqlite);

      final CharacterStory story = (await characters.allStories()).single;
      expect(story.title, 'Old story');
      expect(story.kind, CharacterStoryKind.story);
      expect(story.cover, isNull);
      expect(story.tags, isEmpty);
      expect(story.category, FeedCategory.general);
      expect(story.createdAt, DateTime(2026, 11));
      expect(story.updatedAt, DateTime(2026, 11));

      final CharacterChapter chapter = (await characters.chaptersForStory(
        story.id!,
      )).single;
      expect(chapter.title, 'One');
      expect(chapter.body, 'It began.');
      expect(chapter.cover, isNull);

      final StudioNote note = (await studio.allNotes()).single;
      expect(note.title, 'Old journal');
      expect(note.body, 'Keep me.');
      expect(note.type, StudioNoteType.journal);
      expect(note.category, FeedCategory.general);

      await sqlite.close();
    });
  });
}

/// A bare database with schemaVersion 22 and no tables, used to
/// build a v22-shaped file for the migration test. Its own
/// migration does nothing (no tables to create), so the file it
/// writes stays at v22 until [AppDatabase] reopens it.
class _V22Database extends GeneratedDatabase {
  _V22Database(super.e);

  @override
  int get schemaVersion => 22;

  @override
  List<TableInfo> get allTables => const [];

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => const [];
}

/// The v22 shape of the three tables the migration touches:
/// the stories table with its v22 `kind` column, the chapters
/// table with its v22 `blocks` column, and the notes table with
/// its hero columns — without any v23 column. Plus a stub
/// identities_table: every real database has the full table,
/// and the v25 upgrade creates a trigger on it, so the fixture
/// needs the table (only its id column matters here).
const String _v22TablesSql = '''
CREATE TABLE identities_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT
);
CREATE TABLE character_stories_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  synopsis TEXT NOT NULL DEFAULT '',
  finished INTEGER NOT NULL DEFAULT 0,
  nsfw INTEGER NOT NULL DEFAULT 0,
  kind TEXT NOT NULL DEFAULT 'story',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE character_chapters_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  story_id INTEGER NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  blocks TEXT NOT NULL DEFAULT '[]',
  position INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE studio_notes_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  work_id INTEGER,
  type TEXT NOT NULL DEFAULT 'note',
  tags TEXT NOT NULL DEFAULT '[]',
  images TEXT NOT NULL DEFAULT '[]',
  blocks TEXT NOT NULL DEFAULT '[]',
  links TEXT NOT NULL DEFAULT '[]',
  subtitle TEXT,
  hero_image TEXT,
  hero_mode TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
-- The real v22 schema creates feed_marks too (without the v24
-- saved/content columns): the v24 migration ALTERs it, so the
-- fixture must include it or the migration fails on a table a
-- real v22 install always has.
CREATE TABLE IF NOT EXISTS feed_marks (
  key TEXT PRIMARY KEY,
  favorite INTEGER NOT NULL DEFAULT 0,
  watch_later INTEGER NOT NULL DEFAULT 0,
  read INTEGER NOT NULL DEFAULT 0,
  custom_tags TEXT NOT NULL DEFAULT '[]',
  notes TEXT NOT NULL DEFAULT '',
  title TEXT,
  feed_title TEXT,
  image_url TEXT,
  updated_at TEXT NOT NULL
);
''';
