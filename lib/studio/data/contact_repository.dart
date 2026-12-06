import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/contact.dart';
import 'package:e1547/studio/data/repository.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores the Contact List in the app's Drift database (table
/// `contacts`, schema v19 — same raw-SQL pattern as
/// `UsefulPagesRepository`). The list starts empty: no seed
/// entries.
///
/// Local contact images live in the app support directory
/// (`studio_contacts`, like the template files in
/// `studio_templates`): the `image` column holds the
/// [CharacterImage] JSON, and the repository deletes a local
/// file when its contact is deleted or the image is replaced —
/// so no orphaned files pile up.
class ContactRepository {
  ContactRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  Future<void> _log({
    required String action,
    required String target,
    String? detail,
  }) async {
    await database.customStatement(
      'INSERT INTO studio_history_table '
      '(action, section, target, detail, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [action, 'contact', target, detail, DateTime.now().toIso8601String()],
    );
  }

  Future<List<Contact>> all() async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT * FROM contacts ORDER BY created_at ASC, id ASC')
        .get();
    return rows.map((row) => Contact.fromRow(row.data)).toList();
  }

  Future<Contact?> get(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM contacts WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return Contact.fromRow(rows.single.data);
  }

  /// The characters linked to [contact] — their fursonas / OCs
  /// from the Characters gallery, in gallery order. This is the
  /// accessor the works editor reads: when a contact is chosen
  /// as the requester of a request or work, offer one of these
  /// characters. Ids with no character anymore (deleted since
  /// they were linked) are skipped, never thrown on.
  Future<List<StudioCharacter>> linkedCharacters(Contact contact) async {
    if (contact.characterIds.isEmpty) return const [];
    final List<StudioCharacter> all = await CharacterRepository(
      database: database,
    ).all();
    final Set<int> wanted = contact.characterIds.toSet();
    return all
        .where(
          (character) => character.id != null && wanted.contains(character.id),
        )
        .toList();
  }

  /// The user's own contact ("My Contact"), if one was marked
  /// self — at most one row ever has the flag (see
  /// [setSelfContact]).
  Future<Contact?> getSelfContact() async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT * FROM contacts WHERE is_self = 1 LIMIT 1')
        .get();
    if (rows.isEmpty) return null;
    return Contact.fromRow(rows.single.data);
  }

  /// Marks [contactId] as the user's own contact, clearing the
  /// flag on every other contact first — at most one self
  /// contact can exist.
  Future<void> setSelfContact(int contactId) async {
    await database.customStatement(
      'UPDATE contacts SET is_self = 0 WHERE is_self = 1',
    );
    await database.customStatement(
      'UPDATE contacts SET is_self = 1 WHERE id = ?',
      [contactId],
    );
    final Contact? contact = await get(contactId);
    if (contact != null) {
      await _log(action: 'updated', target: contact.name, detail: 'My Contact');
    }
    version.value++;
  }

  /// Inserts [contact] and returns its new id. A contact
  /// inserted as self clears the flag on all others first (see
  /// [setSelfContact]).
  Future<int> insert(Contact contact) async {
    final DateTime now = DateTime.now();
    final Contact stored = contact.copyWith(createdAt: now);
    if (stored.isSelf) {
      await database.customStatement(
        'UPDATE contacts SET is_self = 0 WHERE is_self = 1',
      );
    }
    final String? imageJson = stored.image == null
        ? null
        : jsonEncode(stored.image!.toJson());
    await database.customStatement(
      'INSERT INTO contacts (name, methods, image, characters, '
      'category, custom_label, is_artist, artist_pages, '
      'provider_page, is_self, artist_tag, artist_tag_source, '
      'artist_tag_link, character_tags, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        stored.name,
        jsonEncode(stored.methods.map((m) => m.toJson()).toList()),
        imageJson,
        jsonEncode(stored.characterIds),
        stored.category.name,
        stored.customLabel,
        if (stored.isArtist) 1 else 0,
        jsonEncode(stored.artistPages),
        stored.providerPage,
        if (stored.isSelf) 1 else 0,
        stored.artistTag,
        stored.artistTagSource,
        stored.artistTagLink,
        jsonEncode(stored.characterTags.map((tag) => tag.toJson()).toList()),
        stored.createdAt.toIso8601String(),
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    await _log(action: 'created', target: stored.name);
    version.value++;
    return row.read<int>('id');
  }

  Future<void> update(Contact contact) async {
    final int? id = contact.id;
    if (id == null) {
      throw ArgumentError('Cannot update a contact without an id.');
    }
    // A replaced or removed local image is deleted: its file
    // would otherwise stay in the contacts folder forever.
    final Contact? old = await get(id);
    final CharacterImage? oldImage = old?.image;
    if (oldImage != null &&
        oldImage.isLocal &&
        (contact.image == null ||
            !contact.image!.isLocal ||
            contact.image!.path != oldImage.path)) {
      await deleteLocalImageFile(oldImage.path);
    }
    // A contact updated to self clears the flag on all others
    // first — at most one self contact can exist.
    if (contact.isSelf) {
      await database.customStatement(
        'UPDATE contacts SET is_self = 0 WHERE is_self = 1 AND id != ?',
        [id],
      );
    }
    final String? imageJson = contact.image == null
        ? null
        : jsonEncode(contact.image!.toJson());
    await database.customStatement(
      'UPDATE contacts SET name = ?, methods = ?, image = ?, '
      'characters = ?, category = ?, custom_label = ?, '
      'is_artist = ?, artist_pages = ?, provider_page = ?, '
      'is_self = ?, artist_tag = ?, artist_tag_source = ?, '
      'artist_tag_link = ?, character_tags = ? WHERE id = ?',
      [
        contact.name,
        jsonEncode(contact.methods.map((m) => m.toJson()).toList()),
        imageJson,
        jsonEncode(contact.characterIds),
        contact.category.name,
        contact.customLabel,
        if (contact.isArtist) 1 else 0,
        jsonEncode(contact.artistPages),
        contact.providerPage,
        if (contact.isSelf) 1 else 0,
        contact.artistTag,
        contact.artistTagSource,
        contact.artistTagLink,
        jsonEncode(contact.characterTags.map((tag) => tag.toJson()).toList()),
        id,
      ],
    );
    await _log(action: 'updated', target: contact.name);
    version.value++;
  }

  Future<void> delete(int id) async {
    final Contact? old = await get(id);
    final CharacterImage? oldImage = old?.image;
    if (oldImage != null && oldImage.isLocal) {
      await deleteLocalImageFile(oldImage.path);
    }
    await database.customStatement('DELETE FROM contacts WHERE id = ?', [id]);
    if (old != null) {
      await _log(action: 'deleted', target: old.name);
    }
    version.value++;
  }

  // -------------------------------------------------------- local images

  Future<Directory> contactsDirectory() async {
    final Directory dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'studio_contacts'),
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Stores a picked image file in the contacts folder and
  /// returns the stored file name.
  Future<String> storeLocalImageFile(File source, String fileName) async {
    final Directory dir = await contactsDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await source.copy(p.join(dir.path, name));
    return name;
  }

  /// Stores raw bytes as a local contact image and returns the
  /// stored file name. The picker's bytes fallback: on Android
  /// the file picker can return a content URI it cannot resolve
  /// to a path (`PlatformFile.path == null`), and then the bytes
  /// (`withData: true`) are the only copy of the file.
  Future<String> storeLocalImageBytes(Uint8List bytes, String fileName) async {
    final Directory dir = await contactsDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await File(p.join(dir.path, name)).writeAsBytes(bytes);
    return name;
  }

  /// The local contact image for [fileName], if it still exists.
  Future<File?> localImageFile(String fileName) async {
    final File file = File(p.join((await contactsDirectory()).path, fileName));
    return file.existsSync() ? file : null;
  }

  /// Deletes a local contact image; never throws (a missing file
  /// is already gone).
  Future<void> deleteLocalImageFile(String fileName) async {
    try {
      final File? file = await localImageFile(fileName);
      await file?.delete();
    } on FileSystemException {
      return;
    }
  }
}
