import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/character_campaign.dart';
import 'package:e1547/studio/data/character_story.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores the user's own characters in the app's Drift database
/// (`characters_table`, created by raw SQL in
/// `lib/app/data/storage.dart` — no generated table code).
///
/// Local images are copied into the app support directory's
/// `characters/` folder; the table only keeps their file names.
/// Deleting a character deletes its local image files too (remote
/// `url` images are never touched).
///
/// This repository also stores the characters-mode writing
/// data (schema v21): the creation tasks and campaigns with
/// their mission bitácora, and the stories with their chapters
/// and cast — all local tables, same raw-SQL pattern.
///
/// [version] is static on purpose: every repository instance —
/// every page — shares it, so a write from an editor refreshes
/// every character page behind it. (It was per-instance first:
/// an edit made in the editor never refreshed the gallery behind
/// it, because the editor bumped its own instance's notifier.)
class CharacterRepository {
  CharacterRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  /// Logs one Characters/Stories change into the shared
  /// activity table (task 12 Characters Timeline; same table
  /// and shape as `StudioRepository._log` — no new schema).
  Future<void> _log({
    required String action,
    required String section,
    required String target,
    String? detail,
  }) async {
    await database.customStatement(
      'INSERT INTO studio_history_table '
      '(action, section, target, detail, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [action, section, target, detail, DateTime.now().toIso8601String()],
    );
  }

  /// Columns written on insert/update, in order (no `id`: it
  /// auto-increments).
  static const List<String> _columns = [
    'name',
    'type',
    'species',
    'description',
    'stories',
    'lore',
    'wishes',
    'values_text',
    'skills',
    'gender_identity',
    'sexuality',
    'pronouns',
    'images',
    'tags',
    'tag_source',
    'tag_link',
    'tag_updated',
    'profile_source',
    'book_attachments',
    'linked_items',
    'nicknames',
    'reference_sheet',
    'is_adopt_or_fandom_species',
    'creator_artist',
    'creator_artist_url',
    'species_url',
    'adopt_terms',
    'extra_fields',
    'is_roleplay',
    'roleplay_skills',
    'roleplay_currency',
    'roleplay_enemies',
    'roleplay_allies',
    'roleplay_missions',
    'roleplay_blocks',
    'appearance',
    'history_timeline',
    'personality',
    'likes_dislikes',
    'inventory',
    'voice',
    'credits_links',
    'nsfw_fetishes',
    'nsfw_genitals',
    'nsfw_lewd_skills',
    'nsfw_allowed',
    'nsfw_not_allowed',
    'is_nsfw',
    'nsfw_blocks',
    'roleplay_system',
    'franchise',
    'source_kind',
    'created_at',
    'updated_at',
  ];

  List<Object?> _values(StudioCharacter character) => [
    character.name,
    character.type.name,
    character.species,
    character.description,
    character.stories,
    character.lore,
    character.wishes,
    character.values,
    character.skills,
    character.genderIdentity,
    character.sexuality,
    character.pronouns,
    jsonEncode(character.images.map((image) => image.toJson()).toList()),
    jsonEncode(character.tags),
    character.tagSource,
    character.tagLink,
    character.tagUpdated?.toIso8601String(),
    character.profileSource,
    jsonEncode(character.bookAttachments.map((book) => book.toJson()).toList()),
    jsonEncode(character.linkedItems.map((item) => item.toJson()).toList()),
    jsonEncode(character.nicknames),
    character.referenceSheet == null
        ? null
        : jsonEncode(character.referenceSheet!.toJson()),
    character.isAdoptOrFandomSpecies ? 1 : 0,
    character.creatorArtist,
    character.creatorArtistUrl,
    character.speciesUrl,
    character.adoptTerms,
    jsonEncode(character.infoBlocks.map((block) => block.toJson()).toList()),
    character.isRoleplay ? 1 : 0,
    jsonEncode(
      character.roleplaySkills.map((skill) => skill.toJson()).toList(),
    ),
    character.roleplayCurrency,
    character.roleplayEnemies,
    character.roleplayAllies,
    character.roleplayMissions,
    jsonEncode(
      character.roleplayBlocks.map((block) => block.toJson()).toList(),
    ),
    character.appearance,
    character.historyTimeline,
    character.personality,
    character.likesDislikes,
    character.inventory,
    character.voice,
    character.creditsLinks,
    character.nsfwFetishes,
    character.nsfwGenitals,
    character.nsfwLewdSkills,
    character.nsfwAllowed,
    character.nsfwNotAllowed,
    character.isNsfw ? 1 : 0,
    jsonEncode(character.nsfwBlocks.map((b) => b.toJson()).toList()),

    character.roleplaySystem,
    character.franchise,
    character.sourceKind,
    character.createdAt.toIso8601String(),
    character.updatedAt.toIso8601String(),
  ];

  Future<List<StudioCharacter>> all() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM characters_table ORDER BY updated_at DESC, id DESC',
        )
        .get();
    return rows.map((row) => StudioCharacter.fromRow(row.data)).toList();
  }

  Future<StudioCharacter?> get(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM characters_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return StudioCharacter.fromRow(rows.single.data);
  }

  /// Inserts [character] and returns its new id.
  Future<int> insert(StudioCharacter character) async {
    final DateTime now = DateTime.now();
    final StudioCharacter stored = character.copyWith(
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(_columns.length, '?').join(', ');
    await database.customStatement(
      'INSERT INTO characters_table (${_columns.join(', ')}) '
      'VALUES ($placeholders)',
      _values(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    await _log(
      action: 'created',
      section: 'character',
      target: character.name,
      detail: character.type.label,
    );
    version.value++;
    return row.read<int>('id');
  }

  Future<void> update(StudioCharacter character) async {
    final int? id = character.id;
    if (id == null) {
      throw ArgumentError('Cannot update a character without an id.');
    }
    final StudioCharacter stored = character.copyWith(
      updatedAt: DateTime.now(),
    );
    final String assignments = _columns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE characters_table SET $assignments WHERE id = ?',
      [..._values(stored), id],
    );
    await _log(
      action: 'updated',
      section: 'character',
      target: character.name,
      detail: character.type.label,
    );
    version.value++;
  }

  /// Deletes the character and its local image files.
  Future<void> delete(int id) async {
    final StudioCharacter? character = await get(id);
    await database.customStatement(
      'DELETE FROM characters_table WHERE id = ?',
      [id],
    );
    if (character != null) {
      for (final CharacterImage image in character.images) {
        if (image.isLocal) {
          await deleteLocalImage(image.path);
        }
      }
      await _log(
        action: 'deleted',
        section: 'character',
        target: character.name,
        detail: character.type.label,
      );
    }
    version.value++;
  }

  // ------------------------------------------------------- campaigns

  static const List<String> _campaignColumns = [
    'name',
    'system',
    'notes',
    'created_at',
    'updated_at',
  ];

  List<Object?> _campaignValues(CharacterCampaign campaign) => [
    campaign.name,
    campaign.system,
    campaign.notes,
    campaign.createdAt.toIso8601String(),
    campaign.updatedAt.toIso8601String(),
  ];

  Future<List<CharacterCampaign>> allCampaigns() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_campaigns_table ORDER BY updated_at DESC, id DESC',
        )
        .get();
    return rows.map((row) => CharacterCampaign.fromRow(row.data)).toList();
  }

  /// Inserts [campaign] and returns its new id.
  Future<int> insertCampaign(CharacterCampaign campaign) async {
    final DateTime now = DateTime.now();
    final CharacterCampaign stored = campaign.copyWith(
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(
      _campaignColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO character_campaigns_table (${_campaignColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _campaignValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  Future<void> updateCampaign(CharacterCampaign campaign) async {
    final int? id = campaign.id;
    if (id == null) {
      throw ArgumentError('Cannot update a campaign without an id.');
    }
    final CharacterCampaign stored = campaign.copyWith(
      updatedAt: DateTime.now(),
    );
    final String assignments = _campaignColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE character_campaigns_table SET $assignments WHERE id = ?',
      [..._campaignValues(stored), id],
    );
    version.value++;
  }

  /// Deletes the campaign and its missions (no foreign-key
  /// cascade is declared on the tables — see storage.dart v21).
  Future<void> deleteCampaign(int id) async {
    await database.customStatement(
      'DELETE FROM character_missions_table WHERE campaign_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM character_campaigns_table WHERE id = ?',
      [id],
    );
    version.value++;
  }

  // -------------------------------------------------------- missions

  static const List<String> _missionColumns = [
    'campaign_id',
    'title',
    'notes',
    'done',
    'position',
    'created_at',
    'updated_at',
  ];

  List<Object?> _missionValues(CharacterMission mission) => [
    mission.campaignId,
    mission.title,
    mission.notes,
    if (mission.done) 1 else 0,
    mission.position,
    mission.createdAt.toIso8601String(),
    mission.updatedAt.toIso8601String(),
  ];

  /// The campaign's missions in bitácora order (position).
  Future<List<CharacterMission>> missionsForCampaign(int campaignId) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_missions_table WHERE campaign_id = ? '
          'ORDER BY position ASC, id ASC',
          variables: [Variable.withInt(campaignId)],
        )
        .get();
    return rows.map((row) => CharacterMission.fromRow(row.data)).toList();
  }

  /// Inserts [mission] at the end of its campaign and returns its
  /// new id.
  Future<int> insertMission(CharacterMission mission) async {
    final QueryRow row = await database
        .customSelect(
          'SELECT COALESCE(MAX(position), -1) + 1 AS next '
          'FROM character_missions_table WHERE campaign_id = ?',
          variables: [Variable.withInt(mission.campaignId)],
        )
        .getSingle();
    final DateTime now = DateTime.now();
    final CharacterMission stored = mission.copyWith(
      position: row.read<int>('next'),
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(
      _missionColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO character_missions_table (${_missionColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _missionValues(stored),
    );
    final QueryRow idRow = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return idRow.read<int>('id');
  }

  Future<void> updateMission(CharacterMission mission) async {
    final int? id = mission.id;
    if (id == null) {
      throw ArgumentError('Cannot update a mission without an id.');
    }
    final CharacterMission stored = mission.copyWith(updatedAt: DateTime.now());
    final String assignments = _missionColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE character_missions_table SET $assignments WHERE id = ?',
      [..._missionValues(stored), id],
    );
    version.value++;
  }

  /// Flips only the done flag (no activity entry — checking a
  /// mission off is not history worth keeping).
  Future<void> setMissionDone(CharacterMission mission, bool done) async {
    final int? id = mission.id;
    if (id == null) {
      throw ArgumentError('Cannot update a mission without an id.');
    }
    await database.customStatement(
      'UPDATE character_missions_table SET done = ?, updated_at = ? '
      'WHERE id = ?',
      [if (done) 1 else 0, DateTime.now().toIso8601String(), id],
    );
    version.value++;
  }

  Future<void> deleteMission(int id) async {
    await database.customStatement(
      'DELETE FROM character_missions_table WHERE id = ?',
      [id],
    );
    version.value++;
  }

  /// Moves [mission] one step up (`up: true`) or down in its
  /// campaign, swapping positions with its neighbour. A no-op
  /// at the ends.
  Future<void> moveMission(CharacterMission mission, {required bool up}) async {
    final List<CharacterMission> missions = await missionsForCampaign(
      mission.campaignId,
    );
    final int index = missions.indexWhere((m) => m.id == mission.id);
    final int swapIndex = up ? index - 1 : index + 1;
    if (index < 0 || swapIndex < 0 || swapIndex >= missions.length) return;
    final CharacterMission other = missions[swapIndex];
    await database.customStatement(
      'UPDATE character_missions_table SET position = ? WHERE id = ?',
      [other.position, mission.id],
    );
    await database.customStatement(
      'UPDATE character_missions_table SET position = ? WHERE id = ?',
      [mission.position, other.id],
    );
    version.value++;
  }

  // -------------------------------------------------- creation tasks

  static const List<String> _creationTaskColumns = [
    'character_id',
    'title',
    'notes',
    'due_date',
    'done',
    'created_at',
    'updated_at',
  ];

  List<Object?> _creationTaskValues(CharacterCreationTask task) => [
    task.characterId,
    task.title,
    task.notes,
    task.dueDate?.toIso8601String(),
    if (task.done) 1 else 0,
    task.createdAt.toIso8601String(),
    task.updatedAt.toIso8601String(),
  ];

  Future<List<CharacterCreationTask>> allCreationTasks() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_creation_tasks_table ORDER BY '
          'done ASC, due_date IS NULL ASC, due_date ASC, updated_at DESC, id ASC',
        )
        .get();
    return rows.map((row) => CharacterCreationTask.fromRow(row.data)).toList();
  }

  /// Inserts [task] and returns its new id.
  Future<int> insertCreationTask(CharacterCreationTask task) async {
    final DateTime now = DateTime.now();
    final CharacterCreationTask stored = task.copyWith(
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(
      _creationTaskColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO character_creation_tasks_table '
      '(${_creationTaskColumns.join(', ')}) VALUES ($placeholders)',
      _creationTaskValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  Future<void> updateCreationTask(CharacterCreationTask task) async {
    final int? id = task.id;
    if (id == null) {
      throw ArgumentError('Cannot update a creation task without an id.');
    }
    final CharacterCreationTask stored = task.copyWith(
      updatedAt: DateTime.now(),
    );
    final String assignments = _creationTaskColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE character_creation_tasks_table SET $assignments WHERE id = ?',
      [..._creationTaskValues(stored), id],
    );
    version.value++;
  }

  /// Flips only the done flag (no activity entry — checking a
  /// task off is not history worth keeping).
  Future<void> setCreationTaskDone(
    CharacterCreationTask task,
    bool done,
  ) async {
    final int? id = task.id;
    if (id == null) {
      throw ArgumentError('Cannot update a creation task without an id.');
    }
    await database.customStatement(
      'UPDATE character_creation_tasks_table SET done = ?, updated_at = ? '
      'WHERE id = ?',
      [if (done) 1 else 0, DateTime.now().toIso8601String(), id],
    );
    version.value++;
  }

  Future<void> deleteCreationTask(int id) async {
    await database.customStatement(
      'DELETE FROM character_creation_tasks_table WHERE id = ?',
      [id],
    );
    version.value++;
  }

  // ---------------------------------------------------------- stories

  static const List<String> _storyColumns = [
    'title',
    'synopsis',
    'finished',
    'nsfw',
    'kind',
    'cover',
    'tags',
    'category',
    'author',
    'author_url',
    'source',
    'source_url',
    'external_id',
    'rating',
    'word_count',
    'created_at',
    'updated_at',
  ];

  List<Object?> _storyValues(CharacterStory story) {
    final String? cover = story.cover == null
        ? null
        : jsonEncode(story.cover!.toJson());
    return [
      story.title,
      story.synopsis,
      if (story.finished) 1 else 0,
      if (story.nsfw) 1 else 0,
      story.kind.name,
      cover,
      jsonEncode(story.tags),
      story.category.name,
      story.author,
      story.authorUrl,
      story.source,
      story.sourceUrl,
      story.externalId,
      story.rating,
      story.wordCount,
      story.createdAt.toIso8601String(),
      story.updatedAt.toIso8601String(),
    ];
  }

  Future<List<CharacterStory>> allStories() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_stories_table ORDER BY updated_at DESC, id DESC',
        )
        .get();
    return rows.map((row) => CharacterStory.fromRow(row.data)).toList();
  }

  Future<CharacterStory?> getStory(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_stories_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return CharacterStory.fromRow(rows.single.data);
  }

  /// The already-imported story for a fanfic [source] +
  /// [externalId] pair, or null when it was never imported —
  /// the dedupe key for fanfic import/update (schema v26).
  Future<CharacterStory?> findStoryByExternal(
    String source,
    String externalId,
  ) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_stories_table '
          'WHERE source = ? AND external_id = ? ORDER BY id ASC',
          variables: [
            Variable.withString(source),
            Variable.withString(externalId),
          ],
        )
        .get();
    if (rows.isEmpty) return null;
    return CharacterStory.fromRow(rows.first.data);
  }

  /// The already-imported story for a fanfic [source] +
  /// canonical [sourceUrl] pair, or null. Fallback for
  /// imports stored before their external id took its
  /// current form, so Gallery still opens the exact story.
  Future<CharacterStory?> findStoryBySourceUrl(
    String source,
    String sourceUrl,
  ) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_stories_table '
          'WHERE source = ? AND source_url = ? ORDER BY id ASC',
          variables: [
            Variable.withString(source),
            Variable.withString(sourceUrl),
          ],
        )
        .get();
    if (rows.isEmpty) return null;
    return CharacterStory.fromRow(rows.first.data);
  }

  /// Inserts [story] and returns its new id.
  Future<int> insertStory(CharacterStory story) async {
    final DateTime now = DateTime.now();
    final CharacterStory stored = story.copyWith(
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(
      _storyColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO character_stories_table (${_storyColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _storyValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    await _log(
      action: 'created',
      section: 'story',
      target: story.title,
      detail: story.kind.label,
    );
    version.value++;
    return row.read<int>('id');
  }

  Future<void> updateStory(CharacterStory story) async {
    final int? id = story.id;
    if (id == null) {
      throw ArgumentError('Cannot update a story without an id.');
    }
    final CharacterStory stored = story.copyWith(updatedAt: DateTime.now());
    final String assignments = _storyColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE character_stories_table SET $assignments WHERE id = ?',
      [..._storyValues(stored), id],
    );
    await _log(
      action: 'updated',
      section: 'story',
      target: story.title,
      detail: story.kind.label,
    );
    version.value++;
  }

  /// Bumps [storyId]'s modification date to now: a chapter or
  /// cast change modifies the story, so the story resurfaces
  /// in the feed and the stories list by its updated date
  /// (build 2 — the story's own edits already bump it through
  /// [updateStory]).
  Future<void> touchStory(int storyId) async {
    await database.customStatement(
      'UPDATE character_stories_table SET updated_at = ? WHERE id = ?',
      [DateTime.now().toIso8601String(), storyId],
    );
    version.value++;
  }

  /// Deletes the story, its chapters and its cast rows (no
  /// foreign-key cascade is declared on the tables — see
  /// storage.dart v21).
  Future<void> deleteStory(int id) async {
    final CharacterStory? story = await getStory(id);
    await database.customStatement(
      'DELETE FROM character_chapters_table WHERE story_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM character_story_cast_table WHERE story_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM character_stories_table WHERE id = ?',
      [id],
    );
    if (story != null) {
      await _log(
        action: 'deleted',
        section: 'story',
        target: story.title,
        detail: story.kind.label,
      );
    }
    version.value++;
  }

  /// Chapter changes log against their story (task 12): the
  /// Timeline row reads «Created <story> • Chapter: <title>».
  Future<void> _logChapter(String action, CharacterChapter chapter) async {
    final CharacterStory? story = await getStory(chapter.storyId);
    await _log(
      action: action,
      section: 'story',
      target: story?.title ?? chapter.title,
      detail: chapter.title.isEmpty ? 'Chapter' : 'Chapter: ${chapter.title}',
    );
  }

  // --------------------------------------------------------- chapters

  static const List<String> _chapterColumns = [
    'story_id',
    'title',
    'body',
    'blocks',
    'position',
    'cover',
    'external_id',
    'source_url',
    'created_at',
    'updated_at',
  ];

  /// The values for [chapter]. When the chapter carries blocks,
  /// [CharacterChapter.body] is synced from the text blocks on
  /// save — blocks are authoritative, the body column stays as
  /// the plain text for old readers and search.
  List<Object?> _chapterValues(CharacterChapter chapter) {
    final String body = chapter.blocks.isEmpty
        ? chapter.body
        : chapter.blocksPlainText;
    final String? cover = chapter.cover == null
        ? null
        : jsonEncode(chapter.cover!.toJson());
    return [
      chapter.storyId,
      chapter.title,
      body,
      journalBlocksToJson(chapter.blocks),
      chapter.position,
      cover,
      chapter.externalId,
      chapter.sourceUrl,
      chapter.createdAt.toIso8601String(),
      chapter.updatedAt.toIso8601String(),
    ];
  }

  /// The story's chapters in reading order (position).
  Future<List<CharacterChapter>> chaptersForStory(int storyId) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_chapters_table WHERE story_id = ? '
          'ORDER BY position ASC, id ASC',
          variables: [Variable.withInt(storyId)],
        )
        .get();
    return rows.map((row) => CharacterChapter.fromRow(row.data)).toList();
  }

  /// Inserts [chapter] at the end of its story and returns its
  /// new id.
  Future<int> insertChapter(CharacterChapter chapter) async {
    final QueryRow row = await database
        .customSelect(
          'SELECT COALESCE(MAX(position), -1) + 1 AS next '
          'FROM character_chapters_table WHERE story_id = ?',
          variables: [Variable.withInt(chapter.storyId)],
        )
        .getSingle();
    final DateTime now = DateTime.now();
    final CharacterChapter stored = chapter.copyWith(
      position: row.read<int>('next'),
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(
      _chapterColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO character_chapters_table (${_chapterColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _chapterValues(stored),
    );
    final QueryRow idRow = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    await _logChapter('created', chapter);
    await touchStory(chapter.storyId);
    version.value++;
    return idRow.read<int>('id');
  }

  Future<void> updateChapter(CharacterChapter chapter) async {
    final int? id = chapter.id;
    if (id == null) {
      throw ArgumentError('Cannot update a chapter without an id.');
    }
    final CharacterChapter stored = chapter.copyWith(updatedAt: DateTime.now());
    final String assignments = _chapterColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE character_chapters_table SET $assignments WHERE id = ?',
      [..._chapterValues(stored), id],
    );
    await _logChapter('updated', chapter);
    await touchStory(chapter.storyId);
    version.value++;
  }

  Future<void> deleteChapter(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT story_id, title FROM character_chapters_table '
          'WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    final int? storyId = rows.isEmpty
        ? null
        : rows.single.read<int>('story_id');
    final String? chapterTitle = rows.isEmpty
        ? null
        : rows.single.read<String?>('title');
    await database.customStatement(
      'DELETE FROM character_chapters_table WHERE id = ?',
      [id],
    );
    if (storyId != null) {
      final CharacterStory? story = await getStory(storyId);
      await _log(
        action: 'deleted',
        section: 'story',
        target: story?.title ?? chapterTitle ?? 'Story',
        detail: chapterTitle == null || chapterTitle.isEmpty
            ? 'Chapter'
            : 'Chapter: $chapterTitle',
      );
      await touchStory(storyId);
    }
    version.value++;
  }

  /// Moves [chapter] one step up (`up: true`) or down in its
  /// story, swapping positions with its neighbour. A no-op at
  /// the ends.
  Future<void> moveChapter(CharacterChapter chapter, {required bool up}) async {
    final List<CharacterChapter> chapters = await chaptersForStory(
      chapter.storyId,
    );
    final int index = chapters.indexWhere((c) => c.id == chapter.id);
    final int swapIndex = up ? index - 1 : index + 1;
    if (index < 0 || swapIndex < 0 || swapIndex >= chapters.length) return;
    final CharacterChapter other = chapters[swapIndex];
    await database.customStatement(
      'UPDATE character_chapters_table SET position = ? WHERE id = ?',
      [other.position, chapter.id],
    );
    await database.customStatement(
      'UPDATE character_chapters_table SET position = ? WHERE id = ?',
      [chapter.position, other.id],
    );
    await touchStory(chapter.storyId);
    version.value++;
  }

  // ------------------------------------------------------------- cast

  /// The characters in [storyId]'s cast ("elenco"), in gallery
  /// order. Cast rows whose character was deleted since are
  /// skipped, never thrown on.
  Future<List<StudioCharacter>> storyCast(int storyId) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT character_id FROM character_story_cast_table '
          'WHERE story_id = ? ORDER BY id ASC',
          variables: [Variable.withInt(storyId)],
        )
        .get();
    final List<StudioCharacter> cast = [];
    for (final QueryRow row in rows) {
      final StudioCharacter? character = await get(
        row.read<int>('character_id'),
      );
      if (character != null) cast.add(character);
    }
    return cast;
  }

  /// Stories/fanfics whose cast includes [characterId].
  Future<List<CharacterStory>> storiesForCharacter(int characterId) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT story_id FROM character_story_cast_table '
          'WHERE character_id = ?',
          variables: [Variable.withInt(characterId)],
        )
        .get();
    final List<CharacterStory> stories = [];
    for (final QueryRow row in rows) {
      final CharacterStory? story = await getStory(row.read<int>('story_id'));
      if (story != null) stories.add(story);
    }
    stories.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return stories;
  }

  /// Adds [characterId] to [storyId]'s cast. A no-op when it is
  /// already there (the table is unique on the pair).
  Future<void> addToCast(int storyId, int characterId) async {
    await database.customStatement(
      'INSERT OR IGNORE INTO character_story_cast_table '
      '(story_id, character_id, created_at) VALUES (?, ?, ?)',
      [storyId, characterId, DateTime.now().toIso8601String()],
    );
    await touchStory(storyId);
    version.value++;
  }

  Future<void> removeFromCast(int storyId, int characterId) async {
    await database.customStatement(
      'DELETE FROM character_story_cast_table '
      'WHERE story_id = ? AND character_id = ?',
      [storyId, characterId],
    );
    await touchStory(storyId);
    version.value++;
  }

  // ------------------------------------------------------ relationships

  static const List<String> _relationshipColumns = [
    'character_id',
    'related_character_id',
    'relation',
    'created_at',
  ];

  List<Object?> _relationshipValues(CharacterRelationship relationship) => [
    relationship.characterId,
    relationship.relatedCharacterId,
    relationship.relation,
    relationship.createdAt.toIso8601String(),
  ];

  /// The relations of [characterId] — who it is related to and
  /// how. Relations whose other character was deleted since are
  /// skipped, never thrown on.
  Future<List<CharacterRelationship>> relationshipsForCharacter(
    int characterId,
  ) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM character_relationships WHERE character_id = ? '
          'ORDER BY created_at ASC, id ASC',
          variables: [Variable.withInt(characterId)],
        )
        .get();
    final List<CharacterRelationship> relationships = [];
    for (final QueryRow row in rows) {
      final CharacterRelationship relationship = CharacterRelationship.fromRow(
        row.data,
      );
      if (await get(relationship.relatedCharacterId) == null) continue;
      relationships.add(relationship);
    }
    return relationships;
  }

  /// The characters [characterId] is related to, with the
  /// relation each one carries.
  Future<List<(StudioCharacter, String)>> relatedCharacters(
    int characterId,
  ) async {
    final List<CharacterRelationship> relationships =
        await relationshipsForCharacter(characterId);
    final List<(StudioCharacter, String)> related = [];
    for (final CharacterRelationship relationship in relationships) {
      final StudioCharacter? character = await get(
        relationship.relatedCharacterId,
      );
      if (character != null) {
        related.add((character, relationship.relation));
      }
    }
    return related;
  }

  /// Adds a relation. A no-op when the pair already has one
  /// (the table is unique on the pair) — use
  /// [updateRelationship] to change the relation kind.
  Future<int> insertRelationship(CharacterRelationship relationship) async {
    final CharacterRelationship stored = relationship.copyWith(
      createdAt: DateTime.now(),
    );
    final String placeholders = List.filled(
      _relationshipColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT OR IGNORE INTO character_relationships '
      '(${_relationshipColumns.join(', ')}) VALUES ($placeholders)',
      _relationshipValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  Future<void> updateRelationship(CharacterRelationship relationship) async {
    final int? id = relationship.id;
    if (id == null) {
      throw ArgumentError('Cannot update a relationship without an id.');
    }
    final String assignments = _relationshipColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE character_relationships SET $assignments WHERE id = ?',
      [..._relationshipValues(relationship), id],
    );
    version.value++;
  }

  Future<void> deleteRelationship(int id) async {
    await database.customStatement(
      'DELETE FROM character_relationships WHERE id = ?',
      [id],
    );
    version.value++;
  }

  /// Removes the relation between [characterId] and
  /// [relatedCharacterId], if any.
  Future<void> removeRelationship(
    int characterId,
    int relatedCharacterId,
  ) async {
    await database.customStatement(
      'DELETE FROM character_relationships '
      'WHERE character_id = ? AND related_character_id = ?',
      [characterId, relatedCharacterId],
    );
    version.value++;
  }

  /// Folder that holds the characters' local images.
  Future<Directory> charactersDirectory() async {
    final Directory dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'characters'),
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies [source] into the characters folder and returns the
  /// file name to store on the character.
  Future<String> storeLocalImage(File source, String fileName) async {
    final Directory dir = await charactersDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await source.copy(p.join(dir.path, name));
    return name;
  }

  /// Writes [bytes] into the characters folder and returns the
  /// file name to store on the character — the fallback when the
  /// picker returns a file without a readable path (Android
  /// content URIs, e.g. picking from Google Photos), mirroring
  /// the bytes fallback in StudioRepository.
  Future<String> storeLocalImageBytes(Uint8List bytes, String fileName) async {
    final Directory dir = await charactersDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await File(p.join(dir.path, name)).writeAsBytes(bytes);
    return name;
  }

  /// The local image file for [fileName], if it still exists.
  Future<File?> localImageFile(String fileName) async {
    final File file = File(
      p.join((await charactersDirectory()).path, fileName),
    );
    return file.existsSync() ? file : null;
  }

  /// Deletes a local image file; never throws (a missing file is
  /// already gone).
  Future<void> deleteLocalImage(String fileName) async {
    try {
      final File? file = await localImageFile(fileName);
      await file?.delete();
    } on FileSystemException {
      return;
    }
  }
}
