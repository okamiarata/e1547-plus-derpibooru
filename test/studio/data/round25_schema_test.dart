import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// The round-25 data layer (schema v22): the migration from v21,
/// the new tables (depicted characters, feed marks, artist
/// requests, lore entries, relationships) and the extended models
/// (manual metadata, contacts, materials, notes/journals,
/// characters, stories/chapters). Pure repository tests on
/// in-memory databases — no widgets, no network.
///
/// The migration group builds a real v21-shaped database file
/// (through a bare [GeneratedDatabase] with schemaVersion 21,
/// so no v22 DDL runs on it), then reopens it with [AppDatabase]
/// and proves the 21→22 upgrade keeps every row and backfills
/// the chapter blocks.
void main() {
  group('schema v22 fresh create', () {
    late AppDatabase sqlite;
    late StudioRepository studio;
    late CharacterRepository characters;
    late ContactRepository contacts;

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      studio = StudioRepository(database: sqlite);
      characters = CharacterRepository(database: sqlite);
      contacts = ContactRepository(database: sqlite);
    });

    tearDown(() => sqlite.close());

    test('schemaVersion is 29 and every new table exists', () async {
      expect(sqlite.schemaVersion, 29);
      // Touch the database so onCreate runs, then ask sqlite.
      await studio.allNotes();
      final List<QueryRow> rows = await sqlite
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND "
            "name IN ('depicted_characters', 'manual_work_characters', "
            "'feed_marks', 'artist_requests', 'character_relationships', "
            "'lore_entries')",
          )
          .get();
      expect(rows.map((row) => row.read<String>('name')).toSet(), {
        'depicted_characters',
        'manual_work_characters',
        'feed_marks',
        'artist_requests',
        'character_relationships',
        'lore_entries',
      });
    });

    test('manual published work round-trips its metadata', () async {
      final int id = await studio.insertManualPublished(
        ManualPublishedWork(
          title: 'Sunset YCH',
          url: 'https://derpibooru.org/images/1',
          tags: ['sunset', 'ych'],
          description: 'A warm sunset piece.',
          uploadDate: DateTime(2026, 12),
          requesterName: 'Juno',
          publicationLinks: [
            'https://derpibooru.org/images/1',
            'https://e621.net/posts/2',
          ],
        ),
      );
      final ManualPublishedWork? loaded = await studio.getManualPublished(id);
      expect(loaded, isNotNull);
      expect(loaded!.tags, ['sunset', 'ych']);
      expect(loaded.description, 'A warm sunset piece.');
      expect(loaded.uploadDate, DateTime(2026, 12));
      expect(loaded.requesterName, 'Juno');
      expect(loaded.requesterContactId, isNull);
      expect(loaded.publicationLinks, [
        'https://derpibooru.org/images/1',
        'https://e621.net/posts/2',
      ]);

      final int contactId = await contacts.insert(
        Contact(name: 'Juno', category: ContactCategory.partner),
      );
      await studio.updateManualPublished(
        loaded.copyWith(
          requesterContactId: contactId,
          clearRequesterName: true,
          tags: ['sunset'],
        ),
      );
      final ManualPublishedWork? updated = await studio.getManualPublished(id);
      expect(updated!.requesterContactId, contactId);
      expect(updated.requesterName, isNull);
      expect(updated.tags, ['sunset']);
    });

    test('depicted characters: CRUD, join, search and owner', () async {
      final int contactId = await contacts.insert(
        Contact(name: 'Client', category: ContactCategory.client),
      );
      final int luna = await studio.insertDepictedCharacter(
        DepictedCharacter(
          name: 'Luna',
          franchise: 'My Little Pony',
          image: const CharacterImage(kind: 'url', path: 'https://x/luna.png'),
          ownerContactId: contactId,
          kind: DepictedCharacterKind.ych,
        ),
      );
      final int jack = await studio.insertDepictedCharacter(
        DepictedCharacter(
          name: 'Jack',
          franchise: 'Beastars',
          image: const CharacterImage(kind: 'url', path: 'https://x/jack.png'),
        ),
      );
      final int manualId = await studio.insertManualPublished(
        ManualPublishedWork(title: 'Duo', kind: PublishedWorkKind.fanArt),
      );

      await studio.linkDepictedCharacter(manualId, luna);
      await studio.linkDepictedCharacter(manualId, jack);
      // Linking twice does not duplicate.
      await studio.linkDepictedCharacter(manualId, luna);
      List<DepictedCharacter> linked = await studio.depictedCharactersForManual(
        manualId,
      );
      expect(linked.map((c) => c.name), ['Luna', 'Jack']);

      await studio.unlinkDepictedCharacter(manualId, luna);
      linked = await studio.depictedCharactersForManual(manualId);
      expect(linked.map((c) => c.name), ['Jack']);

      await studio.setDepictedCharactersForManual(manualId, [luna, jack]);
      linked = await studio.depictedCharactersForManual(manualId);
      expect(linked.map((c) => c.name), ['Luna', 'Jack']);

      final List<DepictedCharacter> all = await studio.allDepictedCharacters();
      expect(all.map((c) => c.name).toSet(), {'Luna', 'Jack'});
      expect(
        (await studio.allDepictedCharacters(
          query: 'beastars',
        )).map((c) => c.name),
        ['Jack'],
      );
      expect(
        (await studio.allDepictedCharacters(
          kind: DepictedCharacterKind.ych,
        )).map((c) => c.name),
        ['Luna'],
      );
      expect(
        (await studio.depictedCharactersForOwner(contactId)).map((c) => c.name),
        ['Luna'],
      );

      await studio.updateDepictedCharacter(
        (await studio.getDepictedCharacter(
          luna,
        ))!.copyWith(franchise: 'MLP: FiM'),
      );
      expect((await studio.getDepictedCharacter(luna))!.franchise, 'MLP: FiM');

      await studio.deleteDepictedCharacter(luna);
      expect(await studio.getDepictedCharacter(luna), isNull);
      expect(
        (await studio.depictedCharactersForManual(manualId)).map((c) => c.name),
        ['Jack'],
      );

      await studio.deleteManualPublished(manualId);
      expect(await studio.depictedCharactersForManual(manualId), isEmpty);
      expect(await studio.getDepictedCharacter(jack), isNotNull);
    });

    test('contacts: artist/provider, isArtist and self', () async {
      expect(isArtistContact(Contact(name: 'A')), isFalse);
      expect(isArtistContact(Contact(name: 'B', isArtist: true)), isTrue);
      expect(
        isArtistContact(Contact(name: 'C', category: ContactCategory.artist)),
        isTrue,
      );
      expect(
        Contact(name: 'D', isArtist: true).categoryLabel,
        'Friend • Artist',
      );

      final int artistId = await contacts.insert(
        Contact(
          name: 'Mara',
          category: ContactCategory.artist,
          artistPages: const ['https://derpibooru.org/tags/artist%3Amara'],
          artistTag: 'mara',
          artistTagSource: 'derpibooru',
          artistTagLink: 'https://derpibooru.org/images/9',
          characterTags: const [
            ContactCharacterTag(tag: 'mara_oc', source: 'derpibooru'),
          ],
        ),
      );
      final int providerId = await contacts.insert(
        Contact(
          name: 'Paper Shop',
          category: ContactCategory.provider,
          providerPage: 'https://papershop.example',
        ),
      );
      final Contact artist = (await contacts.get(artistId))!;
      expect(artist.artistPages, ['https://derpibooru.org/tags/artist%3Amara']);
      expect(artist.artistTag, 'mara');
      expect(artist.artistTagSource, 'derpibooru');
      expect(artist.artistTagLink, 'https://derpibooru.org/images/9');
      expect(artist.characterTags, [
        const ContactCharacterTag(tag: 'mara_oc', source: 'derpibooru'),
      ]);
      expect(
        (await contacts.get(providerId))!.providerPage,
        'https://papershop.example',
      );

      // Self: marking one clears the others, on every path.
      expect(await contacts.getSelfContact(), isNull);
      await contacts.setSelfContact(artistId);
      expect((await contacts.getSelfContact())!.id, artistId);
      await contacts.setSelfContact(providerId);
      expect((await contacts.getSelfContact())!.id, providerId);
      expect((await contacts.get(artistId))!.isSelf, isFalse);

      final int third = await contacts.insert(
        Contact(name: 'Me', isSelf: true),
      );
      expect((await contacts.getSelfContact())!.id, third);
      expect((await contacts.get(providerId))!.isSelf, isFalse);
      await contacts.update(
        (await contacts.get(providerId))!.copyWith(isSelf: true),
      );
      expect((await contacts.getSelfContact())!.id, providerId);
      expect((await contacts.get(third))!.isSelf, isFalse);
    });

    test('materials link to a provider contact', () async {
      final int providerId = await contacts.insert(
        Contact(name: 'Paper Shop', category: ContactCategory.provider),
      );
      await studio.insertMaterial(
        StudioMaterial(name: 'Watercolor paper', provider: 'Paper Shop'),
      );
      final int linked = await studio.insertMaterial(
        StudioMaterial(
          name: 'Brush set',
          provider: 'Paper Shop',
          providerContactId: providerId,
        ),
      );
      final List<StudioMaterial> forProvider = await studio
          .materialsByProviderContact(providerId);
      expect(forProvider.map((m) => m.name), ['Brush set']);
      expect(forProvider.single.providerContactId, providerId);
      // The free-text provider name stays as the display fallback.
      expect(forProvider.single.provider, 'Paper Shop');
      expect((await studio.getMaterial(linked))!.providerContactId, providerId);
      await studio.updateMaterial(
        (await studio.getMaterial(
          linked,
        ))!.copyWith(clearProviderContactId: true),
      );
      expect(await studio.materialsByProviderContact(providerId), isEmpty);
    });

    test('feed marks: upsert, lists and search', () async {
      const String link = 'https://example.com/post/1';
      expect(await studio.getFeedMark(link), isNull);

      await studio.setFeedMarkFields(
        link,
        favorite: true,
        title: 'Sunset news',
        feedTitle: 'Art Blog',
        imageUrl: 'https://example.com/img.png',
      );
      FeedMark? mark = await studio.getFeedMark(link);
      expect(mark!.favorite, isTrue);
      expect(mark.watchLater, isFalse);
      expect(mark.read, isFalse);
      expect(mark.title, 'Sunset news');

      await studio.setFeedMarkFields(
        link,
        watchLater: true,
        customTags: ['sunset', 'ref'],
        notes: 'Use as reference for the YCH',
      );
      mark = await studio.getFeedMark(link);
      expect(mark!.favorite, isTrue);
      expect(mark.watchLater, isTrue);
      expect(mark.customTags, ['sunset', 'ref']);
      expect(mark.notes, 'Use as reference for the YCH');

      await studio.setFeedMarkFields(link, read: true);
      expect((await studio.listFavoriteFeedMarks()).map((m) => m.key), [link]);
      expect((await studio.listWatchLaterFeedMarks()).map((m) => m.key), [
        link,
      ]);
      expect((await studio.listReadFeedMarks()).map((m) => m.key), [link]);

      // Search matches custom tags, notes and title.
      expect((await studio.searchFeedMarks('sunset')).map((m) => m.key), [
        link,
      ]);
      expect((await studio.searchFeedMarks('reference')).map((m) => m.key), [
        link,
      ]);
      expect((await studio.searchFeedMarks('nope')).map((m) => m.key), isEmpty);

      // Journals use 'journal:<id>' keys.
      await studio.setFeedMarkFields(
        'journal:7',
        favorite: true,
        title: 'My journal',
      );
      expect((await studio.listFavoriteFeedMarks()).map((m) => m.key).toSet(), {
        link,
        'journal:7',
      });
      expect((await studio.getFeedMark('journal:7'))!.journalId, 7);

      // Unmarking everything deletes the row instead of keeping
      // an empty mark.
      await studio.setFeedMarkFields(
        link,
        favorite: false,
        watchLater: false,
        read: false,
        customTags: const [],
        notes: '',
      );
      expect(await studio.getFeedMark(link), isNull);
    });

    test('artist requests: CRUD, per-artist list and overdue', () async {
      final int artistId = await contacts.insert(
        Contact(name: 'Mara', category: ContactCategory.artist),
      );
      final DateTime past = DateTime.now().subtract(const Duration(days: 3));
      final DateTime future = DateTime.now().add(const Duration(days: 3));
      final int overdueId = await studio.insertArtistRequest(
        ArtistRequest(
          artistContactId: artistId,
          description: 'YCH of Luna',
          tags: ['ych'],
          references: ['https://derpibooru.org/images/1'],
          characterIds: [5],
          agreedDate: past,
        ),
      );
      final int futureId = await studio.insertArtistRequest(
        ArtistRequest(
          artistContactId: artistId,
          description: 'Sketch',
          agreedDate: future,
        ),
      );
      final int deliveredId = await studio.insertArtistRequest(
        ArtistRequest(
          artistContactId: artistId,
          description: 'Old icon',
          agreedDate: past,
          status: ArtistRequestStatus.delivered,
          deliveredLink: 'https://derpibooru.org/images/2',
        ),
      );

      final ArtistRequest overdue = (await studio.getArtistRequest(overdueId))!;
      expect(overdue.isOverdue, isTrue);
      expect((await studio.getArtistRequest(futureId))!.isOverdue, isFalse);
      expect((await studio.getArtistRequest(deliveredId))!.isOverdue, isFalse);
      expect((await studio.listOverdueArtistRequests()).map((r) => r.id), [
        overdueId,
      ]);
      expect((await studio.artistRequestsForContact(artistId)).length, 3);
      expect(
        (await studio.allArtistRequests(
          status: ArtistRequestStatus.delivered,
        )).map((r) => r.id),
        [deliveredId],
      );

      await studio.setArtistRequestStatus(
        overdue,
        ArtistRequestStatus.delivered,
      );
      expect((await studio.getArtistRequest(overdueId))!.isOverdue, isFalse);
      expect(await studio.listOverdueArtistRequests(), isEmpty);

      await studio.updateArtistRequest(
        (await studio.getArtistRequest(
          futureId,
        ))!.copyWith(description: 'Sketch, coloured'),
      );
      expect(
        (await studio.getArtistRequest(futureId))!.description,
        'Sketch, coloured',
      );

      await studio.deleteArtistRequest(deliveredId);
      expect(await studio.getArtistRequest(deliveredId), isNull);
      expect((await studio.artistRequestsForContact(artistId)).length, 2);
    });

    test('characters: mainstream type, franchise and relationships', () async {
      final int legoshi = await characters.insert(
        StudioCharacter(
          name: 'Legoshi',
          type: CharacterType.mainstream,
          franchise: 'Beastars',
          sourceKind: 'anime',
          description: 'A grey wolf.',
        ),
      );
      final int haru = await characters.insert(
        StudioCharacter(
          name: 'Haru',
          type: CharacterType.mainstream,
          franchise: 'Beastars',
          sourceKind: 'anime',
        ),
      );
      final StudioCharacter loaded = (await characters.get(legoshi))!;
      expect(loaded.type, CharacterType.mainstream);
      expect(loaded.franchise, 'Beastars');
      expect(loaded.sourceKind, 'anime');

      await characters.insertRelationship(
        CharacterRelationship(characterId: legoshi, relatedCharacterId: haru),
      );
      // Inserting the same pair again is a no-op for the list.
      await characters.insertRelationship(
        CharacterRelationship(characterId: legoshi, relatedCharacterId: haru),
      );
      List<CharacterRelationship> rels = await characters
          .relationshipsForCharacter(legoshi);
      expect(rels, hasLength(1));
      expect(rels.single.relation, 'friend');
      expect(await characters.relatedCharacters(legoshi), hasLength(1));
      expect(
        (await characters.relatedCharacters(legoshi)).single.$1.name,
        'Haru',
      );

      await characters.updateRelationship(
        rels.single.copyWith(relation: 'close friend'),
      );
      rels = await characters.relationshipsForCharacter(legoshi);
      expect(rels.single.relation, 'close friend');

      await characters.removeRelationship(legoshi, haru);
      expect(await characters.relationshipsForCharacter(legoshi), isEmpty);

      final int secondRelId = await characters.insertRelationship(
        CharacterRelationship(characterId: legoshi, relatedCharacterId: haru),
      );
      await characters.deleteRelationship(secondRelId);
      expect(await characters.relationshipsForCharacter(legoshi), isEmpty);
    });

    test('stories: kind, and chapters keep body in sync with blocks', () async {
      final int storyId = await characters.insertStory(
        CharacterStory(title: 'Road', kind: CharacterStoryKind.fanfic),
      );
      expect(
        (await characters.getStory(storyId))!.kind,
        CharacterStoryKind.fanfic,
      );
      expect((await characters.getStory(storyId))!.isFanfic, isTrue);

      final int chapterId = await characters.insertChapter(
        CharacterChapter(
          storyId: storyId,
          title: 'One',
          blocks: [
            JournalBlock.text('It began.'),
            JournalBlock.text('And went on.'),
          ],
        ),
      );
      CharacterChapter chapter = (await characters.chaptersForStory(
        storyId,
      )).single;
      expect(chapter.id, chapterId);
      expect(chapter.blocks.map((b) => b.text), ['It began.', 'And went on.']);
      // The body column was synced from the text blocks.
      expect(chapter.body, 'It began.\n\nAnd went on.');

      await characters.updateChapter(
        chapter.copyWith(blocks: [JournalBlock.text('A new start.')]),
      );
      chapter = (await characters.chaptersForStory(storyId)).single;
      expect(chapter.body, 'A new start.');
      expect(chapter.blocks.single.text, 'A new start.');

      // A plain-text chapter (no blocks) keeps its body.
      await characters.insertChapter(
        CharacterChapter(storyId: storyId, title: 'Two', body: 'Plain.'),
      );
      final List<CharacterChapter> chapters = await characters.chaptersForStory(
        storyId,
      );
      expect(chapters[1].body, 'Plain.');
      expect(chapters[1].blocks, isEmpty);
      // Display still reads a body-only chapter as one block.
      expect(chapters[1].displayBlocks.single.text, 'Plain.');
    });

    test('notes: journal type, tags, images, blocks and links', () async {
      final int id = await studio.insertNote(
        StudioNote(
          title: 'Beastars thoughts',
          type: StudioNoteType.journal,
          tags: ['beastars', 'lore'],
          subtitle: 'On Legoshi',
          heroImage: 'https://example.com/hero.png',
          heroMode: NoteHeroMode.single,
          images: const [
            NoteImage(kind: 'url', value: 'https://example.com/a.png'),
            NoteImage(kind: 'post', value: 'https://derpibooru.org/images/1'),
          ],
          blocks: [
            JournalBlock.text('First paragraph.'),
            JournalBlock.image(kind: 'url', value: 'https://example.com/a.png'),
            JournalBlock.context(3),
          ],
          links: const [
            NoteLink(targetType: 'character', targetId: 2),
            NoteLink(
              targetType: 'feed',
              targetLink: 'https://example.com/post/1',
            ),
          ],
        ),
      );
      final StudioNote loaded = (await studio.getNote(id))!;
      expect(loaded.isJournal, isTrue);
      expect(loaded.tags, ['beastars', 'lore']);
      expect(loaded.subtitle, 'On Legoshi');
      expect(loaded.heroImage, 'https://example.com/hero.png');
      expect(loaded.heroMode, NoteHeroMode.single);
      expect(loaded.images.map((i) => i.kind), ['url', 'post']);
      expect(loaded.blocks.map((b) => b.type), [
        JournalBlockType.text,
        JournalBlockType.image,
        JournalBlockType.context,
      ]);
      expect(loaded.blocks[2].loreEntryId, 3);
      expect(loaded.blocksPlainText, 'First paragraph.');
      expect(loaded.links.map((l) => l.targetType), ['character', 'feed']);
      expect(loaded.links[0].targetId, 2);

      await studio.updateNote(loaded.copyWith(type: StudioNoteType.note));
      expect((await studio.getNote(id))!.isJournal, isFalse);

      // A plain note keeps the old shape.
      final int plainId = await studio.insertNote(
        StudioNote(title: 'Quick', body: 'Buy paper.'),
      );
      final StudioNote plain = (await studio.getNote(plainId))!;
      expect(plain.type, StudioNoteType.note);
      expect(plain.body, 'Buy paper.');
      expect(plain.blocks, isEmpty);
      expect(plain.tags, isEmpty);
    });

    test('lore entries: CRUD, sources and recent', () async {
      final int first = await studio.insertLoreEntry(
        LoreEntry(
          title: 'Cherryton',
          blocks: [JournalBlock.text('A school for animals.')],
          linkedEntities: const [
            LoreLinkedEntity(type: 'character', id: 1),
            LoreLinkedEntity(type: 'place'),
          ],
        ),
      );
      final int second = await studio.insertLoreEntry(
        LoreEntry(
          title: 'WikiFur: Jack',
          source: LoreSource.imported,
          sourceUrl: 'https://en.wikifur.com/wiki/Jack',
          blocks: [JournalBlock.text('Imported.')],
        ),
      );
      await studio.insertLoreEntry(
        LoreEntry(
          title: 'Fandom link',
          source: LoreSource.link,
          sourceUrl: 'https://beastars.fandom.com/wiki/Legoshi',
        ),
      );

      final LoreEntry loaded = (await studio.getLoreEntry(first))!;
      expect(loaded.title, 'Cherryton');
      expect(loaded.source, LoreSource.local);
      expect(loaded.plainText, 'A school for animals.');
      expect(loaded.linkedEntities, [
        const LoreLinkedEntity(type: 'character', id: 1),
        const LoreLinkedEntity(type: 'place'),
      ]);
      expect(
        (await studio.getLoreEntry(second))!.sourceUrl,
        'https://en.wikifur.com/wiki/Jack',
      );
      expect((await studio.allLoreEntries(source: LoreSource.link)).length, 1);

      final List<LoreEntry> recent = await studio.recentLoreEntries(limit: 2);
      expect(recent, hasLength(2));

      await studio.updateLoreEntry(loaded.copyWith(title: 'Cherryton Academy'));
      expect((await studio.getLoreEntry(first))!.title, 'Cherryton Academy');

      await studio.deleteLoreEntry(second);
      expect(await studio.getLoreEntry(second), isNull);
      expect((await studio.allLoreEntries()).length, 2);
    });

    test('journal blocks round-trip, unknown types read as text', () {
      final JournalBlock block = JournalBlock.fromJson(
        JournalBlock.character(4).toJson(),
      );
      expect(block.type, JournalBlockType.character);
      expect(block.characterId, 4);
      final JournalBlock unknown = JournalBlock.fromJson(const {
        'type': 'hologram',
        'data': {'text': 'kept'},
      });
      expect(unknown.type, JournalBlockType.text);
      expect(unknown.text, 'kept');
      expect(journalBlocksFromJson('not json'), isEmpty);
      expect(journalBlocksFromJson(null), isEmpty);
    });
  });

  group('isWorkOverdue', () {
    final DateTime now = DateTime(2026, 12, 4, 15, 30);

    test('past + pending is overdue; today and future are not', () {
      expect(
        isWorkOverdue(
          dueDate: DateTime(2026, 12, 3),
          status: 'pending',
          now: now,
        ),
        isTrue,
      );
      expect(
        isWorkOverdue(
          dueDate: DateTime(2026, 12, 4),
          status: 'pending',
          now: now,
        ),
        isFalse,
      );
      expect(
        isWorkOverdue(
          dueDate: DateTime(2026, 12, 4, 23, 59),
          status: 'inProgress',
          now: now,
        ),
        isFalse,
      );
      expect(
        isWorkOverdue(dueDate: DateTime(2026, 12, 5), status: 'done', now: now),
        isFalse,
      );
    });

    test('delivered and published are never overdue', () {
      for (final String status in ['delivered', 'published']) {
        expect(
          isWorkOverdue(dueDate: DateTime(2026), status: status, now: now),
          isFalse,
        );
      }
    });

    test('no date is never overdue; unknown status can be overdue', () {
      expect(isWorkOverdue(status: 'pending', now: now), isFalse);
      expect(isWorkOverdue(dueDate: DateTime(2026, 12), now: now), isTrue);
    });
  });

  group('migration v21 -> v22', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('round25_migration_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('existing rows survive and chapter bodies become blocks', () async {
      final File file = File('${tempDir.path}/v21.db');
      // Build a v21-shaped database: a bare GeneratedDatabase
      // with schemaVersion 21 runs no v22 DDL on it.
      final _V21Database v21 = _V21Database(NativeDatabase(file));
      await v21.customStatement(_v21TablesSql);
      await v21.customStatement('''
        INSERT INTO studio_manual_published_table
        (host, post_id, kind, title, url, created_at)
        VALUES ('derpibooru.org', 1, 'artwork', 'Old manual',
        'https://derpibooru.org/images/1', '2026-11-01T00:00:00.000')
      ''');
      await v21.customStatement('''
        INSERT INTO studio_notes_table (title, body, created_at,
        updated_at) VALUES ('Old note', 'Keep me.',
        '2026-11-01T00:00:00.000', '2026-11-01T00:00:00.000')
      ''');
      await v21.customStatement('''
        INSERT INTO characters_table (name, type, species, images,
        tags, created_at, updated_at) VALUES ('Old Char', 'oc',
        'wolf', '[]', '[]', '2026-11-01T00:00:00.000',
        '2026-11-01T00:00:00.000')
      ''');
      await v21.customStatement('''
        INSERT INTO character_stories_table (title, synopsis,
        finished, nsfw, created_at, updated_at) VALUES ('Old story',
        '', 0, 0, '2026-11-01T00:00:00.000', '2026-11-01T00:00:00.000')
      ''');
      await v21.customStatement('''
        INSERT INTO character_chapters_table (story_id, title, body,
        position, created_at, updated_at) VALUES (1, 'One',
        'It began.', 0, '2026-11-01T00:00:00.000',
        '2026-11-01T00:00:00.000')
      ''');
      await v21.customStatement('''
        INSERT INTO character_chapters_table (story_id, title, body,
        position, created_at, updated_at) VALUES (1, 'Two', '', 1,
        '2026-11-01T00:00:00.000', '2026-11-01T00:00:00.000')
      ''');
      await v21.customStatement('''
        INSERT INTO studio_materials_table (name, category, images,
        tags, price, currency, provider, link, contact, stock,
        created_at, updated_at) VALUES ('Old paper', '', '[]', '[]',
        0, 'MXN', 'Shop', '', '', 0, '2026-11-01T00:00:00.000',
        '2026-11-01T00:00:00.000')
      ''');
      await v21.customStatement('''
        INSERT INTO contacts (name, methods, image, characters,
        category, created_at) VALUES ('Old friend', '[]', NULL,
        '[]', 'friend', '2026-11-01T00:00:00.000')
      ''');
      await v21.close();

      // Reopen with the app database: the 21 -> 22 upgrade runs.
      final AppDatabase sqlite = AppDatabase(NativeDatabase(file));
      expect(sqlite.schemaVersion, 29);
      final StudioRepository studio = StudioRepository(database: sqlite);
      final CharacterRepository characters = CharacterRepository(
        database: sqlite,
      );
      final ContactRepository contacts = ContactRepository(database: sqlite);

      final ManualPublishedWork manual =
          (await studio.allManualPublished()).single;
      expect(manual.title, 'Old manual');
      expect(manual.tags, isEmpty);
      expect(manual.description, '');
      expect(manual.uploadDate, isNull);
      expect(manual.requesterName, isNull);
      expect(manual.requesterContactId, isNull);
      expect(manual.publicationLinks, isEmpty);

      final StudioNote note = (await studio.allNotes()).single;
      expect(note.title, 'Old note');
      expect(note.body, 'Keep me.');
      expect(note.type, StudioNoteType.note);
      expect(note.tags, isEmpty);
      expect(note.blocks, isEmpty);
      expect(note.links, isEmpty);

      final StudioCharacter character = (await characters.all()).single;
      expect(character.name, 'Old Char');
      expect(character.franchise, isNull);
      expect(character.sourceKind, isNull);

      final CharacterStory story = (await characters.allStories()).single;
      expect(story.title, 'Old story');
      expect(story.kind, CharacterStoryKind.story);

      final List<CharacterChapter> chapters = await characters.chaptersForStory(
        story.id!,
      );
      expect(chapters, hasLength(2));
      expect(chapters[0].body, 'It began.');
      expect(chapters[0].blocks.map((b) => b.type), [JournalBlockType.text]);
      expect(chapters[0].blocks.single.text, 'It began.');
      expect(chapters[1].body, '');
      expect(chapters[1].blocks, isEmpty);

      final StudioMaterial material = (await studio.allMaterials()).single;
      expect(material.name, 'Old paper');
      expect(material.providerContactId, isNull);

      final Contact contact = (await contacts.all()).single;
      expect(contact.name, 'Old friend');
      expect(contact.isArtist, isFalse);
      expect(contact.isSelf, isFalse);
      expect(contact.artistPages, isEmpty);
      expect(contact.providerPage, isNull);
      expect(contact.characterTags, isEmpty);

      await sqlite.close();
    });
  });
}

/// A bare database with schemaVersion 21 and no tables, used to
/// build a v21-shaped file for the migration test. Its own
/// migration does nothing (no tables to create), so the file it
/// writes stays at v21 until [AppDatabase] reopens it.
class _V21Database extends GeneratedDatabase {
  _V21Database(super.e);

  @override
  int get schemaVersion => 21;

  @override
  List<TableInfo> get allTables => const [];

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => const [];
}

/// The v21 shape of the tables the migration touches: the v21
/// CREATE TABLEs (base + the v14/v15/v17/v19/v20/v21 additions),
/// without any v22 column or table. Plus a stub
/// identities_table: every real database has the full table,
/// and the v25 upgrade creates a trigger on it, so the fixture
/// needs the table (only its id column matters here).
const String _v21TablesSql = '''
CREATE TABLE identities_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT
);
CREATE TABLE characters_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  species TEXT,
  description TEXT,
  stories TEXT,
  lore TEXT,
  wishes TEXT,
  values_text TEXT,
  skills TEXT,
  gender_identity TEXT,
  sexuality TEXT,
  pronouns TEXT,
  images TEXT NOT NULL DEFAULT '[]',
  tags TEXT NOT NULL DEFAULT '[]',
  tag_source TEXT,
  tag_link TEXT,
  tag_updated TEXT,
  profile_source TEXT,
  roleplay_system TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE studio_manual_published_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  host TEXT NOT NULL,
  post_id INTEGER,
  kind TEXT NOT NULL,
  title TEXT NOT NULL,
  url TEXT NOT NULL,
  thumbnail_url TEXT,
  local_file TEXT,
  nsfw INTEGER NOT NULL DEFAULT 0,
  medium TEXT,
  created_at TEXT NOT NULL
);
CREATE TABLE studio_notes_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  body TEXT,
  work_id INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE character_stories_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  synopsis TEXT NOT NULL DEFAULT '',
  finished INTEGER NOT NULL DEFAULT 0,
  nsfw INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE character_chapters_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  story_id INTEGER NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  position INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE character_story_cast_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  story_id INTEGER NOT NULL,
  character_id INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE(story_id, character_id)
);
CREATE TABLE studio_materials_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT '',
  images TEXT NOT NULL DEFAULT '[]',
  tags TEXT NOT NULL DEFAULT '[]',
  price REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'MXN',
  provider TEXT NOT NULL DEFAULT '',
  link TEXT NOT NULL DEFAULT '',
  contact TEXT NOT NULL DEFAULT '',
  stock INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE contacts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  methods TEXT NOT NULL DEFAULT '[]',
  image TEXT,
  characters TEXT NOT NULL DEFAULT '[]',
  category TEXT NOT NULL DEFAULT 'friend',
  custom_label TEXT,
  created_at TEXT NOT NULL
);
CREATE TABLE studio_history_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  action TEXT NOT NULL,
  section TEXT NOT NULL,
  target TEXT NOT NULL,
  detail TEXT,
  created_at TEXT NOT NULL
);
''';
