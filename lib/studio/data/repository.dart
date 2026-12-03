import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/character.dart';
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
/// [version] is static on purpose: every repository instance —
/// every page — shares it, so a write from an editor refreshes
/// every character page behind it. (It was per-instance first:
/// an edit made in the editor never refreshed the gallery behind
/// it, because the editor bumped its own instance's notifier.)
class CharacterRepository {
  CharacterRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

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
    character.createdAt.toIso8601String(),
    character.updatedAt.toIso8601String(),
  ];

  Future<List<StudioCharacter>> all() async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT * FROM characters_table ORDER BY updated_at DESC')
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
    }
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
