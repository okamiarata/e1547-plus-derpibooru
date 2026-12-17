import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/activity.dart';
import 'package:e1547/studio/data/artist_request.dart';
import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/depicted_character.dart';
import 'package:e1547/studio/data/draft.dart';
import 'package:e1547/studio/data/feed_mark.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/lore_entry.dart';
import 'package:e1547/studio/data/manual_published.dart';
import 'package:e1547/studio/data/material.dart';
import 'package:e1547/studio/data/medium.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/published.dart';
import 'package:e1547/studio/data/quote.dart';
import 'package:e1547/studio/data/reference.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:e1547/studio/data/template.dart';
import 'package:e1547/studio/data/wiki.dart';
import 'package:e1547/studio/data/work.dart';
import 'package:e1547/studio/data/work_link.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores the creator sections in the app's Drift database — works
/// (requests/projects), references, notes, published-post marks,
/// manually recorded published works, upload drafts, published-post
/// links per work, to-do tasks and the activity log (raw SQL in
/// `lib/app/data/storage.dart` — no generated table code).
///
/// Local reference files are copied into the app support
/// directory's `studio_references/` folder; the table only keeps
/// their file names. Deleting a work deletes its linked references
/// (and their local files), notes and tasks with it; deleting a
/// reference deletes its local file too.
///
/// [version] is static on purpose: every repository instance —
/// every page — shares it, so a write from an editor refreshes
/// every studio list page. (The character gallery uses the same
/// static pattern in its own repository.)
///
/// Every write also appends an entry to the activity log, so the
/// History page shows what changed in every section.
class StudioRepository {
  StudioRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  void _bump() => version.value++;

  /// Canonical host key for published marks. Identity hosts may
  /// carry `www.` (Pixiv's preset does), while publication-link
  /// parsers return the bare host; marks must meet in the middle.
  static String _canonicalMarkHost(String host) {
    String name = host.trim().toLowerCase();
    final Uri? uri = Uri.tryParse(name);
    if (uri != null && uri.host.isNotEmpty) {
      name = uri.host;
    } else {
      name = name.split('/').first;
    }
    if (name.startsWith('www.')) name = name.substring(4);
    return name;
  }

  /// Host spellings a mark may already be stored under: the
  /// canonical bare host and its `www.` variant.
  static List<String> _markHostVariants(String host) {
    final String canonical = _canonicalMarkHost(host);
    return [canonical, 'www.$canonical'];
  }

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

  // ---------------------------------------------------------------- works

  static const List<String> _workColumns = [
    'title',
    'kind',
    'requester',
    'requester_contact_id',
    'description',
    'tags',
    'urgency',
    'technique',
    'medium',
    'due_date',
    'status',
    'published_urls',
    'price',
    'budget',
    'currency',
    'software',
    'software_custom',
    'request_type',
    'materials',
    'template_id',
    'character_id',
    'character_tag',
    'character_source',
    'platform',
    'external_url',
    'created_at',
    'updated_at',
  ];

  List<Object?> _workValues(StudioWork work) => [
    work.title,
    work.kind.name,
    work.requester,
    work.requesterContactId,
    work.description,
    jsonEncode(work.tags),
    work.urgency.name,
    work.technique,
    work.medium?.name,
    work.dueDate?.toIso8601String(),
    work.status.name,
    jsonEncode(work.publishedUrls),
    work.price,
    work.budget,
    work.currency?.code,
    work.software?.name,
    work.softwareCustom,
    work.requestType,
    jsonEncode(work.materials.map((material) => material.toJson()).toList()),
    work.templateId,
    work.characterId,
    work.characterTag,
    work.characterSource,
    work.platform,
    work.externalUrl,
    work.createdAt.toIso8601String(),
    work.updatedAt.toIso8601String(),
  ];

  Future<List<StudioWork>> allWorks({
    List<StudioWorkKind>? kinds,
    StudioWorkStatus? status,
  }) async {
    final List<String> conditions = [];
    final List<Object?> variables = [];
    if (kinds != null && kinds.isNotEmpty) {
      conditions.add('kind IN (${List.filled(kinds.length, '?').join(', ')})');
      variables.addAll(kinds.map((kind) => kind.name));
    }
    if (status != null) {
      conditions.add('status = ?');
      variables.add(status.name);
    }
    final String where = conditions.isEmpty
        ? ''
        : ' WHERE ${conditions.join(' AND ')}';
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_works_table$where ORDER BY updated_at DESC, id DESC',
          variables: variables.map(Variable.new).toList(),
        )
        .get();
    return rows.map((row) => StudioWork.fromRow(row.data)).toList();
  }

  Future<StudioWork?> getWork(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_works_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return StudioWork.fromRow(rows.single.data);
  }

  /// Finished but not yet delivered or published, newest first.
  Future<List<StudioWork>> finishedWorks() =>
      allWorks(status: StudioWorkStatus.done);

  /// Inserts [work] and returns its new id.
  Future<int> insertWork(StudioWork work) async {
    final DateTime now = DateTime.now();
    final StudioWork stored = work.copyWith(createdAt: now, updatedAt: now);
    final String placeholders = List.filled(
      _workColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_works_table (${_workColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _workValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(
      action: 'created',
      section: work.kind == StudioWorkKind.project ? 'project' : 'request',
      target: work.title,
    );
    // §220 (Okami 2026-12-13): creating a project/request
    // automatically creates its task, linked to the work so
    // its activities are the work's phases (§217) and it
    // finishes only when the work is Published.
    await insertTask(
      StudioTask(
        title: work.title,
        notes: work.description,
        dueDate: work.dueDate,
        workId: id,
        linkedItems: [
          StudioTaskLink(kind: 'work', ref: '$id', title: work.title),
        ],
      ),
    );
    _bump();
    return id;
  }

  Future<void> updateWork(StudioWork work) async {
    final int? id = work.id;
    if (id == null) {
      throw ArgumentError('Cannot update a work without an id.');
    }
    final StudioWork stored = work.copyWith(updatedAt: DateTime.now());
    final String assignments = _workColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_works_table SET $assignments WHERE id = ?',
      [..._workValues(stored), id],
    );
    await _log(
      action: 'updated',
      section: work.kind == StudioWorkKind.project ? 'project' : 'request',
      target: work.title,
    );
    // §217: a status change through the editor also moves
    // the phase activities of linked tasks.
    await _syncLinkedTasks(id);
    _bump();
  }

  /// Sets only the status (logs a `status` entry, e.g. "Done").
  /// The published-works marks follow the transition: marking a
  /// work published marks each of its linked posts with the
  /// link's kind (so they show on that kind's page), and leaving
  /// published clears those marks again — unless the user
  /// re-marked a post to another kind by hand (see
  /// [clearWorkLinkMark]). The previous status is read back from
  /// the database, never trusted from the passed-in snapshot.
  Future<void> setWorkStatus(StudioWork work, StudioWorkStatus status) async {
    final int? id = work.id;
    if (id == null) {
      throw ArgumentError('Cannot update a work without an id.');
    }
    final StudioWork? current = await getWork(id);
    final bool wasPublished = current?.status == StudioWorkStatus.published;
    await database.customStatement(
      'UPDATE studio_works_table SET status = ?, updated_at = ? '
      'WHERE id = ?',
      [status.name, DateTime.now().toIso8601String(), id],
    );
    await _log(
      action: 'status',
      section: work.kind == StudioWorkKind.project ? 'project' : 'request',
      target: work.title,
      detail: status.label,
    );
    if (status == StudioWorkStatus.published) {
      await _syncWorkLinkMarks(id, published: true);
    } else if (wasPublished) {
      await _syncWorkLinkMarks(id, published: false);
    }
    // §217: linked tasks follow the new phase; the task is
    // finished only when the work is Published.
    await _syncLinkedTasks(id);
    _bump();
  }

  /// Sets only the published URLs (logs an `updated` entry).
  Future<void> setWorkPublishedUrls(StudioWork work, List<String> urls) async {
    final int? id = work.id;
    if (id == null) {
      throw ArgumentError('Cannot update a work without an id.');
    }
    await database.customStatement(
      'UPDATE studio_works_table SET published_urls = ?, '
      'updated_at = ? WHERE id = ?',
      [jsonEncode(urls), DateTime.now().toIso8601String(), id],
    );
    await _log(
      action: 'updated',
      section: work.kind == StudioWorkKind.project ? 'project' : 'request',
      target: work.title,
    );
    _bump();
  }

  /// Marks [work] published and records [url] among its published
  /// URLs (appended once — marking the same URL again does not
  /// duplicate it). One statement, one activity entry.
  Future<void> markWorkPublished(StudioWork work, String url) async {
    final int? id = work.id;
    if (id == null) {
      throw ArgumentError('Cannot update a work without an id.');
    }
    final List<String> urls = List<String>.of(work.publishedUrls);
    if (!urls.contains(url)) {
      urls.add(url);
    }
    await database.customStatement(
      'UPDATE studio_works_table SET status = ?, published_urls = ?, '
      'updated_at = ? WHERE id = ?',
      [
        StudioWorkStatus.published.name,
        jsonEncode(urls),
        DateTime.now().toIso8601String(),
        id,
      ],
    );
    await _log(
      action: 'status',
      section: work.kind == StudioWorkKind.project ? 'project' : 'request',
      target: work.title,
      detail: StudioWorkStatus.published.label,
    );
    // The work just became published: its linked posts get
    // their marks, like a status change to published.
    await _syncWorkLinkMarks(id, published: true);
    await _syncLinkedTasks(id);
    _bump();
  }

  /// Deletes the work and everything linked to it (references and
  /// their local files, notes, tasks).
  Future<void> deleteWork(int id) async {
    final StudioWork? work = await getWork(id);
    final List<StudioReference> references = await allReferences(workId: id);
    for (final StudioReference reference in references) {
      if (reference.isLocal) {
        await deleteLocalReference(reference.path);
      }
      if (reference.thumbnailPath != null) {
        await deleteLocalReference(reference.thumbnailPath!);
      }
    }
    await database.customStatement(
      'DELETE FROM studio_references_table WHERE work_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM studio_notes_table WHERE work_id = ?',
      [id],
    );
    // §217: tasks linked only as an element survive the work;
    // their phase activities become manual again.
    await _unlockPhaseTasks(id);
    await database.customStatement(
      'DELETE FROM studio_tasks_table WHERE work_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM studio_work_links_table WHERE work_id = ?',
      [id],
    );
    // A quote is the user's saved estimate — never delete it
    // with the work; just unlink it (same as drafts).
    await database.customStatement(
      'UPDATE studio_quotes_table SET work_id = NULL WHERE work_id = ?',
      [id],
    );
    // A draft is the user's upload-in-progress — never delete it
    // with the work; just unlink it.
    await database.customStatement(
      'UPDATE studio_drafts_table SET work_id = NULL WHERE work_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM studio_works_table WHERE id = ?',
      [id],
    );
    if (work != null) {
      await _log(
        action: 'deleted',
        section: work.kind == StudioWorkKind.project ? 'project' : 'request',
        target: work.title,
      );
    }
    _bump();
  }

  // ----------------------------------------------------------- references

  static const List<String> _referenceColumns = [
    'title',
    'kind',
    'medium',
    'path',
    'note',
    'work_id',
    'category_type',
    'category_value',
    'thumbnail_path',
    'created_at',
  ];

  List<Object?> _referenceValues(StudioReference reference) => [
    reference.title,
    reference.kind.name,
    reference.medium?.name,
    reference.path,
    reference.note,
    reference.workId,
    reference.categoryType.name,
    reference.categoryValue,
    reference.thumbnailPath,
    reference.createdAt.toIso8601String(),
  ];

  /// All references, optionally for one work — manually added
  /// files first, then newest first (see
  /// [compareReferencesManualFirst], Okami's rule 2026-12-05).
  /// Every reference list in creator mode reads through here,
  /// so the order holds on the References page, the picker, the
  /// work-detail grid and the preview strips alike.
  Future<List<StudioReference>> allReferences({int? workId}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          workId == null
              ? 'SELECT * FROM studio_references_table ORDER BY created_at DESC, id DESC'
              : 'SELECT * FROM studio_references_table WHERE work_id = ? '
                    'ORDER BY created_at DESC, id DESC',
          variables: workId == null ? [] : [Variable.withInt(workId)],
        )
        .get();
    final List<StudioReference> references = rows
        .map((row) => StudioReference.fromRow(row.data))
        .toList();
    references.sort(compareReferencesManualFirst);
    return references;
  }

  Future<StudioReference?> getReference(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_references_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return StudioReference.fromRow(rows.single.data);
  }

  Future<int> insertReference(StudioReference reference) async {
    final StudioReference stored = reference.copyWith(
      createdAt: DateTime.now(),
    );
    final String placeholders = List.filled(
      _referenceColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_references_table '
      '(${_referenceColumns.join(', ')}) VALUES ($placeholders)',
      _referenceValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(
      action: 'created',
      section: 'reference',
      target: reference.title,
    );
    _bump();
    return id;
  }

  Future<void> updateReference(StudioReference reference) async {
    final int? id = reference.id;
    if (id == null) {
      throw ArgumentError('Cannot update a reference without an id.');
    }
    final String assignments = _referenceColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_references_table SET $assignments WHERE id = ?',
      [..._referenceValues(reference), id],
    );
    await _log(
      action: 'updated',
      section: 'reference',
      target: reference.title,
    );
    _bump();
  }

  Future<void> deleteReference(int id) async {
    final StudioReference? reference = await getReference(id);
    await database.customStatement(
      'DELETE FROM studio_references_table WHERE id = ?',
      [id],
    );
    if (reference != null) {
      if (reference.isLocal) {
        await deleteLocalReference(reference.path);
      }
      await _log(
        action: 'deleted',
        section: 'reference',
        target: reference.title,
      );
    }
    _bump();
  }

  /// Folder that holds the references' local files.
  Future<Directory> referencesDirectory() async {
    final Directory dir = Directory(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'studio_references',
      ),
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies [source] into the references folder and returns the
  /// file name to store on the reference.
  Future<String> storeLocalReference(File source, String fileName) async {
    final Directory dir = await referencesDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await source.copy(p.join(dir.path, name));
    return name;
  }

  /// Writes [bytes] into the references folder and returns the
  /// file name to store on the reference — the fallback when the
  /// picker returns a file without a readable path (Android
  /// content URIs, e.g. picking from Google Photos), mirroring
  /// [storeLocalTemplateBytes].
  Future<String> storeLocalReferenceBytes(
    Uint8List bytes,
    String fileName,
  ) async {
    final Directory dir = await referencesDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await File(p.join(dir.path, name)).writeAsBytes(bytes);
    return name;
  }

  /// The local reference file for [fileName], if it still exists.
  Future<File?> localReferenceFile(String fileName) async {
    final File file = File(
      p.join((await referencesDirectory()).path, fileName),
    );
    return file.existsSync() ? file : null;
  }

  /// Deletes a local reference file; never throws (a missing file
  /// is already gone).
  Future<void> deleteLocalReference(String fileName) async {
    try {
      final File? file = await localReferenceFile(fileName);
      await file?.delete();
    } on FileSystemException {
      return;
    }
  }

  // ---------------------------------------------------------------- notes

  static const List<String> _noteColumns = [
    'title',
    'body',
    'work_id',
    'type',
    'tags',
    'images',
    'blocks',
    'links',
    'subtitle',
    'hero_image',
    'hero_mode',
    'category',
    'created_at',
    'updated_at',
  ];

  List<Object?> _noteValues(StudioNote note) => [
    note.title,
    note.body,
    note.workId,
    note.type.name,
    jsonEncode(note.tags),
    jsonEncode(note.images.map((image) => image.toJson()).toList()),
    journalBlocksToJson(note.blocks),
    jsonEncode(note.links.map((link) => link.toJson()).toList()),
    note.subtitle,
    note.heroImage,
    note.heroMode?.name,
    note.category.name,
    note.createdAt.toIso8601String(),
    note.updatedAt.toIso8601String(),
  ];

  Future<List<StudioNote>> allNotes({int? workId}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          workId == null
              ? 'SELECT * FROM studio_notes_table ORDER BY updated_at DESC, id DESC'
              : 'SELECT * FROM studio_notes_table WHERE work_id = ? '
                    'ORDER BY updated_at DESC, id DESC',
          variables: workId == null ? [] : [Variable.withInt(workId)],
        )
        .get();
    return rows.map((row) => StudioNote.fromRow(row.data)).toList();
  }

  Future<StudioNote?> getNote(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_notes_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return StudioNote.fromRow(rows.single.data);
  }

  Future<int> insertNote(StudioNote note) async {
    final DateTime now = DateTime.now();
    final StudioNote stored = note.copyWith(createdAt: now, updatedAt: now);
    final String placeholders = List.filled(
      _noteColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_notes_table (${_noteColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _noteValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(action: 'created', section: 'note', target: note.title);
    _bump();
    _bumpNotes();
    return id;
  }

  Future<void> updateNote(StudioNote note) async {
    final int? id = note.id;
    if (id == null) {
      throw ArgumentError('Cannot update a note without an id.');
    }
    final StudioNote stored = note.copyWith(updatedAt: DateTime.now());
    final String assignments = _noteColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_notes_table SET $assignments WHERE id = ?',
      [..._noteValues(stored), id],
    );
    await _log(action: 'updated', section: 'note', target: note.title);
    _bump();
    _bumpNotes();
  }

  Future<void> deleteNote(int id) async {
    final StudioNote? note = await getNote(id);
    await database.customStatement(
      'DELETE FROM studio_notes_table WHERE id = ?',
      [id],
    );
    if (note != null) {
      await _log(action: 'deleted', section: 'note', target: note.title);
    }
    _bump();
    _bumpNotes();
  }

  // ------------------------------------------------------- published marks

  /// The mark on one post, if any.
  Future<PublishedWorkMark?> getMark(String host, int postId) async {
    final List<String> variants = _markHostVariants(host);
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_published_table '
          'WHERE host IN (?, ?) AND post_id = ?',
          variables: [
            Variable.withString(variants[0]),
            Variable.withString(variants[1]),
            Variable.withInt(postId),
          ],
        )
        .get();
    if (rows.isEmpty) return null;
    // Canonical spelling wins if both variants somehow exist.
    for (final QueryRow row in rows) {
      if (row.data['host'] == variants[0]) {
        return PublishedWorkMark.fromRow(row.data);
      }
    }
    return PublishedWorkMark.fromRow(rows.first.data);
  }

  /// All marks on one host, keyed by post id (one query for a
  /// whole page of tiles).
  Future<Map<int, PublishedWorkKind>> allMarks(String host) async {
    final Map<int, PublishedWorkMark> details = await allMarkDetails(host);
    return details.map((postId, mark) => MapEntry(postId, mark.kind));
  }

  /// All marks on one host, with their NSFW flags — the full
  /// rows the published-works pages need (kind + flag). Kept
  /// separate from [allMarks] so the works-page link picker,
  /// which only needs kinds, keeps its signature.
  Future<Map<int, PublishedWorkMark>> allMarkDetails(String host) async {
    final List<String> variants = _markHostVariants(host);
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_published_table WHERE host IN (?, ?)',
          variables: [
            Variable.withString(variants[0]),
            Variable.withString(variants[1]),
          ],
        )
        .get();
    final Map<int, PublishedWorkMark> marks = {};
    // www. variant first, canonical spelling overwrites it.
    for (final String variant in variants.reversed) {
      for (final QueryRow row in rows) {
        if (row.data['host'] != variant) continue;
        final PublishedWorkMark mark = PublishedWorkMark.fromRow(row.data);
        marks[mark.postId] = mark;
      }
    }
    return marks;
  }

  /// Every published mark on every host (§140): section folders
  /// resolve marked source posts as folder items, so they need
  /// the marks of one kind without knowing their hosts first.
  /// Canonical host spelling wins over a `www.` duplicate.
  Future<List<PublishedWorkMark>> allPublishedMarks() async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT * FROM studio_published_table')
        .get();
    final Map<String, PublishedWorkMark> marks = {};
    for (final QueryRow row in rows) {
      final PublishedWorkMark mark = PublishedWorkMark.fromRow(row.data);
      final String key = '${_canonicalMarkHost(mark.host)}:${mark.postId}';
      final PublishedWorkMark? existing = marks[key];
      if (existing == null ||
          (existing.host != _canonicalMarkHost(mark.host) &&
              mark.host == _canonicalMarkHost(mark.host))) {
        marks[key] = mark;
      }
    }
    return marks.values.toList();
  }

  /// Marks (or re-marks) a post. When [nsfw] is null the stored
  /// flag is kept (re-marking a post never silently clears an
  /// NSFW flag the user set); pass it explicitly to set the flag
  /// at the same time. [medium] behaves the same way: null keeps
  /// the stored medium, pass one explicitly to set it.
  Future<void> setMark(
    String host,
    int postId,
    PublishedWorkKind kind, {
    bool? nsfw,
    StudioMedium? medium,
  }) async {
    final String canonical = _canonicalMarkHost(host);
    final PublishedWorkMark? existing = await getMark(host, postId);
    final bool flag = nsfw ?? existing?.nsfw ?? false;
    final StudioMedium? storedMedium = medium ?? existing?.medium;
    await database.customStatement(
      'INSERT OR REPLACE INTO studio_published_table '
      '(host, post_id, kind, marked_at, nsfw, medium) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        canonical,
        postId,
        kind.name,
        DateTime.now().toIso8601String(),
        if (flag) 1 else 0,
        storedMedium?.name,
      ],
    );
    await database.customStatement(
      'DELETE FROM studio_published_table WHERE host = ? AND post_id = ?',
      ['www.$canonical', postId],
    );
    await _log(
      action: 'marked',
      section: 'published',
      target: '#$postId on $canonical',
      detail: kind.label,
    );
    _bump();
  }

  /// Sets only a post's medium, leaving its kind and NSFW flag
  /// untouched; null clears it back to unset. A post with no mark
  /// has no stored medium to set (its medium is unset), so this
  /// is a no-op there — categorize the post first, then set the
  /// medium.
  Future<void> setMarkMedium(
    String host,
    int postId,
    StudioMedium? medium,
  ) async {
    final PublishedWorkMark? mark = await getMark(host, postId);
    if (mark == null) return;
    final List<String> variants = _markHostVariants(host);
    await database.customStatement(
      'UPDATE studio_published_table SET medium = ? '
      'WHERE host IN (?, ?) AND post_id = ?',
      [medium?.name, variants[0], variants[1], postId],
    );
    await _log(
      action: 'marked',
      section: 'published',
      target: '#$postId on ${variants[0]}',
      detail: medium == null ? 'No medium' : medium.label,
    );
    _bump();
  }

  /// Flips only a post's NSFW flag, leaving its kind untouched.
  /// A post with no mark has no stored flag to flip (its NSFW
  /// state comes from its rating instead), so this is a no-op
  /// there — categorize the post first, then flip the flag.
  Future<void> setMarkNsfw(String host, int postId, bool nsfw) async {
    final PublishedWorkMark? mark = await getMark(host, postId);
    if (mark == null) return;
    final List<String> variants = _markHostVariants(host);
    await database.customStatement(
      'UPDATE studio_published_table SET nsfw = ? '
      'WHERE host IN (?, ?) AND post_id = ?',
      [if (nsfw) 1 else 0, variants[0], variants[1], postId],
    );
    await _log(
      action: 'marked',
      section: 'published',
      target: '#$postId on ${variants[0]}',
      detail: nsfw ? 'NSFW' : 'SFW',
    );
    _bump();
  }

  /// Local rename overrides on one host (§148), keyed by
  /// post id: the name shown in Creator instead of the
  /// imported one (Bluesky posts have no title). Local only;
  /// the source is never touched.
  Future<Map<int, String>> allPublishedTitles(String host) async {
    final List<String> variants = _markHostVariants(host);
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_published_titles_table '
          'WHERE host IN (?, ?)',
          variables: [
            Variable.withString(variants[0]),
            Variable.withString(variants[1]),
          ],
        )
        .get();
    final Map<int, String> titles = {};
    for (final String variant in variants.reversed) {
      for (final QueryRow row in rows) {
        if (row.data['host'] != variant) continue;
        final String title = (row.data['title'] as String? ?? '').trim();
        if (title.isNotEmpty) titles[row.data['post_id'] as int] = title;
      }
    }
    return titles;
  }

  /// Every local rename override (§148), keyed
  /// `canonicalHost:postId` for folder resolution.
  Future<Map<String, String>> allPublishedTitleOverrides() async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT * FROM studio_published_titles_table')
        .get();
    final Map<String, String> titles = {};
    for (final QueryRow row in rows) {
      final String host = row.data['host'] as String? ?? '';
      final String title = (row.data['title'] as String? ?? '').trim();
      if (title.isEmpty) continue;
      final String key = '${_canonicalMarkHost(host)}:${row.data['post_id']}';
      if (!titles.containsKey(key) || host == _canonicalMarkHost(host)) {
        titles[key] = title;
      }
    }
    return titles;
  }

  /// Sets (or, with null/empty, clears) the local rename of
  /// one source post (§148). Independent of its category
  /// mark, so an unmarked upload can be renamed too.
  Future<void> setPublishedTitle(String host, int postId, String? title) async {
    final String canonical = _canonicalMarkHost(host);
    final String trimmed = title?.trim() ?? '';
    if (trimmed.isEmpty) {
      await database.customStatement(
        'DELETE FROM studio_published_titles_table '
        'WHERE host IN (?, ?) AND post_id = ?',
        [canonical, 'www.$canonical', postId],
      );
    } else {
      await database.customStatement(
        'INSERT OR REPLACE INTO studio_published_titles_table '
        '(host, post_id, title) VALUES (?, ?, ?)',
        [canonical, postId, trimmed],
      );
      await database.customStatement(
        'DELETE FROM studio_published_titles_table '
        'WHERE host = ? AND post_id = ?',
        ['www.$canonical', postId],
      );
    }
    await _log(
      action: 'renamed',
      section: 'published',
      target: '#$postId on $canonical',
      detail: trimmed.isEmpty ? 'Imported name' : trimmed,
    );
    _bump();
  }

  /// Removes a post's mark.
  Future<void> clearMark(String host, int postId) async {
    final List<String> variants = _markHostVariants(host);
    await database.customStatement(
      'DELETE FROM studio_published_table '
      'WHERE host IN (?, ?) AND post_id = ?',
      [variants[0], variants[1], postId],
    );
    await _log(
      action: 'unmarked',
      section: 'published',
      target: '#$postId on ${variants[0]}',
    );
    _bump();
  }

  /// Marks a work's linked post with the link's kind, so it shows
  /// on that kind's published page while the work is published.
  /// A link without a host or post id (a plain URL) has no post
  /// to mark and is skipped.
  Future<void> setWorkLinkMark(StudioWorkLink link) async {
    if (link.host.isEmpty || link.postId == null) return;
    await setMark(link.host, link.postId!, link.kind);
  }

  /// Clears a work's linked post's mark when the work stops being
  /// published — but only when the mark still carries the link's
  /// kind. A post the user re-marked to another kind by hand on
  /// the published page keeps the manual mark.
  Future<void> clearWorkLinkMark(StudioWorkLink link) async {
    if (link.host.isEmpty || link.postId == null) return;
    final PublishedWorkMark? mark = await getMark(link.host, link.postId!);
    if (mark?.kind == link.kind) {
      await clearMark(link.host, link.postId!);
    }
  }

  /// Keeps the published-works marks in step with a work's linked
  /// posts: while the work is published each linked post carries
  /// a mark of the link's kind; when it stops being published the
  /// marks go away (unless re-marked by hand — see
  /// [clearWorkLinkMark]).
  Future<void> _syncWorkLinkMarks(int workId, {required bool published}) async {
    final List<StudioWorkLink> links = await allWorkLinks(workId);
    for (final StudioWorkLink link in links) {
      if (published) {
        await setWorkLinkMark(link);
      } else {
        await clearWorkLinkMark(link);
      }
    }
  }

  // ---------------------------------------------------------------- tasks

  static const List<String> _taskColumns = [
    'title',
    'notes',
    'due_date',
    'reminder_at',
    'done',
    'work_id',
    'kind',
    'scope',
    'notify',
    'location',
    'event_type',
    'event_type_custom',
    'notification_sound_path',
    'cover',
    'linked_items',
    'attendees',
    'activities',
    'external_uid',
    'created_at',
    'updated_at',
  ];

  List<Object?> _taskValues(StudioTask task) => [
    task.title,
    task.notes,
    task.dueDate?.toIso8601String(),
    task.reminderAt?.toIso8601String(),
    if (task.effectiveDone) 1 else 0,
    task.workId,
    task.kind.name,
    task.scope.name,
    if (task.notify) 1 else 0,
    task.location,
    task.isEvent ? (task.toJson()['event_type'] as String) : '',
    task.isEvent ? task.eventTypeCustom : '',
    task.notificationSoundPath,
    task.toJson()['cover'],
    task.toJson()['linked_items'],
    task.isEvent && !task.isMissionScope ? task.toJson()['attendees'] : '[]',
    task.isEvent ? '[]' : task.toJson()['activities'],
    task.externalUid,
    task.createdAt.toIso8601String(),
    task.updatedAt.toIso8601String(),
  ];

  /// §218: one scope at a time — Tasks / Events by default,
  /// Fiction Missions / Quests with [StudioTaskScope.missions].
  /// Legacy rows without the column read as tasks scope.
  Future<List<StudioTask>> allTasks({
    StudioTaskScope scope = StudioTaskScope.tasks,
  }) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_tasks_table ORDER BY '
          'done ASC, due_date IS NULL ASC, due_date ASC, updated_at DESC, id ASC',
        )
        .get();
    return rows
        .map((row) => StudioTask.fromRow(row.data))
        .where((task) => task.scope == scope)
        .toList();
  }

  Future<StudioTask?> getTask(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_tasks_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return StudioTask.fromRow(rows.single.data);
  }

  /// §217: a task linked to a request/project carries that
  /// work's phases as locked activities; the check-ins follow
  /// the work's status and the task is finished only when the
  /// work is Published. Unlinked, phase activities become
  /// manual again (check-ins kept, editable by hand).
  Future<StudioTask> _syncTaskWithWork(StudioTask task) async {
    if (task.isEvent || task.isMissionScope) return task;
    final int? workId = task.linkedWorkId;
    final StudioWork? work = workId == null ? null : await getWork(workId);
    if (work == null) {
      if (!task.hasPhaseActivities) return task;
      return task.copyWith(
        activities: [
          for (final StudioTaskActivity a in task.activities)
            a.copyWith(phase: ''),
        ],
      );
    }
    return task.copyWith(
      activities: phaseActivitiesFor(work.status),
      done: work.status == StudioWorkStatus.published,
    );
  }

  /// §217: after a work's status changes, rewrite its linked
  /// tasks' phase activities and finished flag in place (no
  /// history entry — the work's status entry already says it).
  Future<void> _syncLinkedTasks(int workId) async {
    final StudioWork? work = await getWork(workId);
    for (final StudioTask task in await allTasks()) {
      if (task.isEvent || task.linkedWorkId != workId || task.id == null) {
        continue;
      }
      final StudioTask synced = work == null
          ? task.copyWith(
              activities: [
                for (final StudioTaskActivity a in task.activities)
                  a.copyWith(phase: ''),
              ],
            )
          : task.copyWith(
              activities: phaseActivitiesFor(work.status),
              done: work.status == StudioWorkStatus.published,
            );
      await database.customStatement(
        'UPDATE studio_tasks_table SET done = ?, activities = ?, '
        'updated_at = ? WHERE id = ?',
        [
          if (synced.effectiveDone) 1 else 0,
          synced.toJson()['activities'],
          DateTime.now().toIso8601String(),
          task.id,
        ],
      );
    }
  }

  /// §217: strip the phase lock from tasks linked to a work
  /// that is about to be deleted (they keep their check-ins
  /// as manual activities).
  Future<void> _unlockPhaseTasks(int workId) async {
    for (final StudioTask task in await allTasks()) {
      if (task.workId == workId ||
          task.linkedWorkId != workId ||
          task.id == null ||
          !task.hasPhaseActivities) {
        continue;
      }
      final StudioTask unlocked = task.copyWith(
        activities: [
          for (final StudioTaskActivity a in task.activities)
            a.copyWith(phase: ''),
        ],
      );
      await database.customStatement(
        'UPDATE studio_tasks_table SET activities = ? WHERE id = ?',
        [unlocked.toJson()['activities'], task.id],
      );
    }
  }

  Future<int> insertTask(StudioTask task) async {
    final DateTime now = DateTime.now();
    final StudioTask stored = (await _syncTaskWithWork(
      task,
    )).copyWith(createdAt: now, updatedAt: now);
    final String placeholders = List.filled(
      _taskColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_tasks_table (${_taskColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _taskValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(action: 'created', section: 'task', target: task.title);
    _bump();
    return id;
  }

  Future<void> updateTask(StudioTask task) async {
    final int? id = task.id;
    if (id == null) {
      throw ArgumentError('Cannot update a task without an id.');
    }
    final StudioTask stored = (await _syncTaskWithWork(
      task,
    )).copyWith(updatedAt: DateTime.now());
    final String assignments = _taskColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_tasks_table SET $assignments WHERE id = ?',
      [..._taskValues(stored), id],
    );
    await _log(action: 'updated', section: 'task', target: task.title);
    _bump();
  }

  /// Flips only the done flag (no activity entry — checking a
  /// task off is not history worth keeping).
  Future<void> setTaskDone(StudioTask task, bool done) async {
    final int? id = task.id;
    if (id == null) {
      throw ArgumentError('Cannot update a task without an id.');
    }
    // §217: a task linked to a request/project finishes only
    // when the work is Published; its check-in is not manual.
    final StudioTask current = await getTask(id) ?? task;
    if (!current.isEvent &&
        !current.isMissionScope &&
        current.linkedWorkId != null) {
      final StudioWork? work = await getWork(current.linkedWorkId!);
      if (work != null) {
        throw StateError(
          'This task follows its linked request/project: it is '
          'finished only when that work is Published',
        );
      }
    }
    // §203: unchecked activities block finishing the task.
    if (done && !task.canFinish) {
      throw StateError(
        'Check every activity before marking this task finished',
      );
    }
    await database.customStatement(
      'UPDATE studio_tasks_table SET done = ?, updated_at = ? WHERE id = ?',
      [if (done) 1 else 0, DateTime.now().toIso8601String(), id],
    );
    _bump();
  }

  Future<void> deleteTask(int id) async {
    final StudioTask? task = await getTask(id);
    await database.customStatement(
      'DELETE FROM studio_tasks_table WHERE id = ?',
      [id],
    );
    if (task != null) {
      await _log(action: 'deleted', section: 'task', target: task.title);
    }
    _bump();
  }

  /// Imports parsed .ics tasks/events, skipping UIDs already
  /// imported. Returns how many were added.
  Future<int> importCalendarTasks(List<StudioTask> tasks) async {
    int added = 0;
    for (final StudioTask task in tasks) {
      if (task.externalUid.isNotEmpty) {
        final rows = await database
            .customSelect(
              'SELECT id FROM studio_tasks_table WHERE external_uid = ?',
              variables: [Variable.withString(task.externalUid)],
            )
            .get();
        if (rows.isNotEmpty) continue;
      }
      await insertTask(task);
      added++;
    }
    return added;
  }

  // --------------------------------------------- manual published works

  static const List<String> _manualColumns = [
    'host',
    'post_id',
    'kind',
    'nsfw',
    'medium',
    'title',
    'url',
    'thumbnail_url',
    'local_file',
    'tags',
    'description',
    'upload_date',
    'requester_name',
    'requester_contact_id',
    'publication_links',
    'content_type',
    'cover',
    'created_at',
  ];

  List<Object?> _manualValues(ManualPublishedWork manual) => [
    manual.host,
    manual.postId,
    manual.kind.name,
    if (manual.nsfw) 1 else 0,
    manual.medium?.name,
    manual.title,
    manual.url,
    manual.thumbnailUrl,
    manual.localFile,
    jsonEncode(manual.tags),
    manual.description,
    manual.uploadDate?.toIso8601String(),
    manual.requesterName,
    manual.requesterContactId,
    jsonEncode(manual.publicationLinks),
    manual.contentType,
    manual.cover == null ? null : jsonEncode(manual.cover!.toJson()),
    manual.createdAt.toIso8601String(),
  ];

  Future<List<ManualPublishedWork>> allManualPublished({
    PublishedWorkKind? kind,
  }) async {
    final List<QueryRow> rows = await database
        .customSelect(
          kind == null
              ? 'SELECT * FROM studio_manual_published_table '
                    'ORDER BY created_at DESC, id DESC'
              : 'SELECT * FROM studio_manual_published_table '
                    'WHERE kind = ? ORDER BY created_at DESC, id DESC',
          variables: kind == null ? [] : [Variable.withString(kind.name)],
        )
        .get();
    return rows.map((row) => ManualPublishedWork.fromRow(row.data)).toList();
  }

  Future<ManualPublishedWork?> getManualPublished(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_manual_published_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return ManualPublishedWork.fromRow(rows.single.data);
  }

  Future<int> insertManualPublished(ManualPublishedWork manual) async {
    final ManualPublishedWork stored = manual.copyWith(
      createdAt: DateTime.now(),
    );
    final String placeholders = List.filled(
      _manualColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_manual_published_table '
      '(${_manualColumns.join(', ')}) VALUES ($placeholders)',
      _manualValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(action: 'created', section: 'manual', target: manual.title);
    _bump();
    return id;
  }

  Future<void> updateManualPublished(ManualPublishedWork manual) async {
    final int? id = manual.id;
    if (id == null) {
      throw ArgumentError('Cannot update a manual entry without an id.');
    }
    final String assignments = _manualColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_manual_published_table SET $assignments WHERE id = ?',
      [..._manualValues(manual), id],
    );
    await _log(action: 'updated', section: 'manual', target: manual.title);
    _bump();
  }

  /// Deletes a manual entry and its local file, if it has one.
  Future<void> deleteManualPublished(int id) async {
    final ManualPublishedWork? manual = await getManualPublished(id);
    await database.customStatement(
      'DELETE FROM manual_work_characters WHERE manual_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM studio_manual_published_table WHERE id = ?',
      [id],
    );
    if (manual != null) {
      final String? localFile = manual.localFile;
      if (localFile != null) {
        await deleteLocalManualFile(localFile);
      }
      await _log(action: 'deleted', section: 'manual', target: manual.title);
    }
    _bump();
  }

  /// Folder that holds the manual entries' local files.
  Future<Directory> manualDirectory() async {
    final Directory dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'studio_manual'),
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies [source] into the manual folder and returns the file
  /// name to store on the manual entry.
  Future<String> storeLocalManualFile(File source, String fileName) async {
    final Directory dir = await manualDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await source.copy(p.join(dir.path, name));
    return name;
  }

  /// Writes [bytes] into the manual folder and returns the file
  /// name to store on the manual entry — the fallback when the
  /// picker returns a file without a readable path (Android
  /// content URIs, e.g. picking from Google Photos), mirroring
  /// [storeLocalReferenceBytes].
  Future<String> storeLocalManualFileBytes(
    Uint8List bytes,
    String fileName,
  ) async {
    final Directory dir = await manualDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await File(p.join(dir.path, name)).writeAsBytes(bytes);
    return name;
  }

  /// The local manual file for [fileName], if it still exists.
  Future<File?> localManualFile(String fileName) async {
    final File file = File(p.join((await manualDirectory()).path, fileName));
    return file.existsSync() ? file : null;
  }

  /// Deletes a local manual file; never throws (a missing file is
  /// already gone).
  Future<void> deleteLocalManualFile(String fileName) async {
    try {
      final File? file = await localManualFile(fileName);
      await file?.delete();
    } on FileSystemException {
      return;
    }
  }

  // ------------------------------------------------------------ notes files

  /// A notes-only version signal: bumped ONLY by note/journal
  /// CRUD ([insertNote]/[updateNote]/[deleteNote]) — never by
  /// feed-mark writes. The Feeds page listens to it so an edited
  /// journal reloads in the stream without refetching any feed
  /// (the general [version] bumps on every feed-mark write and
  /// would refetch all feeds per like tap).
  static final ValueNotifier<int> notesVersion = ValueNotifier<int>(0);

  void _bumpNotes() => notesVersion.value++;

  /// Folder that holds the notes/journals' local images.
  Future<Directory> notesDirectory() async {
    final Directory dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'studio_notes'),
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies [source] into the notes folder and returns the file
  /// name to store on the image block / attached image — same
  /// sanitizing + timestamped names as [storeLocalManualFile].
  Future<String> storeLocalNotesFile(File source, String fileName) async {
    final Directory dir = await notesDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await source.copy(p.join(dir.path, name));
    return name;
  }

  /// Writes [bytes] into the notes folder and returns the file
  /// name to store — the fallback when the picker returns a file
  /// without a readable path (Android content URIs, e.g. picking
  /// from Google Photos), mirroring [storeLocalManualFileBytes].
  Future<String> storeLocalNotesFileBytes(
    Uint8List bytes,
    String fileName,
  ) async {
    final Directory dir = await notesDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await File(p.join(dir.path, name)).writeAsBytes(bytes);
    return name;
  }

  /// The local notes file for [fileName], if it still exists.
  Future<File?> localNotesFile(String fileName) async {
    final File file = File(p.join((await notesDirectory()).path, fileName));
    return file.existsSync() ? file : null;
  }

  /// The local file behind an image block / cover [fileName]
  /// (§165): the notes folder first, then the other studio
  /// folders a grid import can point at (manual works,
  /// references, materials, templates, characters) — an image
  /// imported from Creator keeps its original file name, which
  /// lives in that section's folder, not in `studio_notes/`.
  Future<File?> localBlockImageFile(String fileName) async {
    final File? notes = await localNotesFile(fileName);
    if (notes != null) return notes;
    for (final Future<File?> Function(String) lookup in [
      localManualFile,
      localReferenceFile,
      localMaterialFile,
      localTemplateFile,
    ]) {
      final File? file = await lookup(fileName);
      if (file != null) return file;
    }
    final File character = File(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'characters',
        fileName,
      ),
    );
    return character.existsSync() ? character : null;
  }

  /// Deletes a local notes file; never throws (a missing file is
  /// already gone).
  Future<void> deleteLocalNotesFile(String fileName) async {
    try {
      final File? file = await localNotesFile(fileName);
      await file?.delete();
    } on FileSystemException {
      return;
    }
  }

  // ---------------------------------------------------------------- drafts

  static const List<String> _draftColumns = [
    'title',
    'file_name',
    'tags',
    'rating',
    'description',
    'sources',
    'target_ids',
    'anonymous',
    'fa_category',
    'fa_theme',
    'fa_species',
    'fa_gender',
    'fa_scrap',
    'fa_lock_comments',
    'fa_folder_ids',
    'work_id',
    'scheduled_at',
    'content_type',
    'thumbnail',
    'tag_mode',
    'per_source_tags',
    'multi_upload',
    'multi_items',
    'publish_immediately',
    'apply_rating_all',
    'created_at',
    'updated_at',
  ];

  List<Object?> _draftValues(UploadDraft draft) => [
    draft.title,
    draft.fileName,
    jsonEncode(draft.tags),
    draft.rating,
    draft.description,
    jsonEncode(draft.sources),
    jsonEncode(draft.targetIds),
    if (draft.anonymous) 1 else 0,
    draft.faCategory,
    draft.faTheme,
    draft.faSpecies,
    draft.faGender,
    if (draft.faScrap) 1 else 0,
    if (draft.faLockComments) 1 else 0,
    jsonEncode(draft.faFolderIds),
    draft.workId,
    draft.scheduledAt?.toIso8601String(),
    draft.contentType,
    draft.thumbnail,
    draft.tagMode,
    jsonEncode(draft.perSourceTags),
    if (draft.multiUpload) 1 else 0,
    draft.multiItems,
    if (draft.publishImmediately) 1 else 0,
    if (draft.applyRatingAll) 1 else 0,
    draft.createdAt.toIso8601String(),
    draft.updatedAt.toIso8601String(),
  ];

  Future<List<UploadDraft>> allDrafts() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_drafts_table ORDER BY updated_at DESC, id DESC',
        )
        .get();
    return rows.map((row) => UploadDraft.fromRow(row.data)).toList();
  }

  Future<UploadDraft?> getDraft(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_drafts_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return UploadDraft.fromRow(rows.single.data);
  }

  /// Scheduled drafts whose time has come, oldest first.
  Future<List<UploadDraft>> dueDrafts() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_drafts_table WHERE scheduled_at IS NOT '
          'NULL AND scheduled_at <= ? ORDER BY scheduled_at ASC, id ASC',
          variables: [Variable.withString(DateTime.now().toIso8601String())],
        )
        .get();
    return rows.map((row) => UploadDraft.fromRow(row.data)).toList();
  }

  Future<int> insertDraft(UploadDraft draft) async {
    final DateTime now = DateTime.now();
    final UploadDraft stored = draft.copyWith(createdAt: now, updatedAt: now);
    final String placeholders = List.filled(
      _draftColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_drafts_table (${_draftColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _draftValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(action: 'created', section: 'draft', target: draft.title);
    _bump();
    return id;
  }

  Future<void> updateDraft(UploadDraft draft) async {
    final int? id = draft.id;
    if (id == null) {
      throw ArgumentError('Cannot update a draft without an id.');
    }
    final UploadDraft stored = draft.copyWith(updatedAt: DateTime.now());
    final String assignments = _draftColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_drafts_table SET $assignments WHERE id = ?',
      [..._draftValues(stored), id],
    );
    await _log(action: 'updated', section: 'draft', target: draft.title);
    _bump();
  }

  /// Deletes a draft and its local file, if it has one.
  Future<void> deleteDraft(int id) async {
    final UploadDraft? draft = await getDraft(id);
    await database.customStatement(
      'DELETE FROM studio_drafts_table WHERE id = ?',
      [id],
    );
    if (draft != null) {
      final String? fileName = draft.fileName;
      if (fileName != null) {
        await deleteLocalDraftFile(fileName);
      }
      // §642: every stored multi item file goes too.
      for (final String itemFile in _multiItemFileNames(draft.multiItems)) {
        if (itemFile != fileName) await deleteLocalDraftFile(itemFile);
      }
      await _log(action: 'deleted', section: 'draft', target: draft.title);
    }
    _bump();
  }

  /// Folder that holds the drafts' local files.
  Future<Directory> draftsDirectory() async {
    final Directory dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'studio_drafts'),
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies [source] into the drafts folder and returns the file
  /// name to store on the draft.
  Future<String> storeLocalDraftFile(File source, String fileName) async {
    final Directory dir = await draftsDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await source.copy(p.join(dir.path, name));
    return name;
  }

  /// The local draft file for [fileName], if it still exists.
  Future<File?> localDraftFile(String fileName) async {
    final File file = File(p.join((await draftsDirectory()).path, fileName));
    return file.existsSync() ? file : null;
  }

  /// Deletes a local draft file; never throws (a missing file is
  /// already gone).
  Future<void> deleteLocalDraftFile(String fileName) async {
    try {
      final File? file = await localDraftFile(fileName);
      await file?.delete();
    } on FileSystemException {
      return;
    }
  }

  // ------------------------------------------------------------ work links

  static const List<String> _workLinkColumns = [
    'work_id',
    'host',
    'post_id',
    'url',
    'title',
    'kind',
    'created_at',
  ];

  List<Object?> _workLinkValues(StudioWorkLink link) => [
    link.workId,
    link.host,
    link.postId,
    link.url,
    link.title,
    link.kind.name,
    link.createdAt.toIso8601String(),
  ];

  Future<List<StudioWorkLink>> allWorkLinks(int workId) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_work_links_table WHERE work_id = ? '
          'ORDER BY created_at DESC, id DESC',
          variables: [Variable.withInt(workId)],
        )
        .get();
    return rows.map((row) => StudioWorkLink.fromRow(row.data)).toList();
  }

  Future<int> insertWorkLink(StudioWorkLink link) async {
    final StudioWorkLink stored = link.copyWith(createdAt: DateTime.now());
    final String placeholders = List.filled(
      _workLinkColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_work_links_table '
      '(${_workLinkColumns.join(', ')}) VALUES ($placeholders)',
      _workLinkValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(action: 'created', section: 'work-link', target: link.title);
    _bump();
    return id;
  }

  Future<void> deleteWorkLink(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_work_links_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    await database.customStatement(
      'DELETE FROM studio_work_links_table WHERE id = ?',
      [id],
    );
    if (rows.isNotEmpty) {
      final StudioWorkLink link = StudioWorkLink.fromRow(rows.single.data);
      await _log(action: 'deleted', section: 'work-link', target: link.title);
    }
    _bump();
  }

  // ---------------------------------------------------------- templates

  static const List<String> _templateColumns = [
    'name',
    'type',
    'custom_type',
    'cost',
    'currency',
    'medium',
    'software',
    'software_custom',
    'images',
    'materials',
    'created_at',
    'updated_at',
  ];

  List<Object?> _templateValues(StudioTemplate template) => [
    template.name,
    template.type.name,
    template.customType,
    template.cost,
    template.currency.code,
    template.medium.name,
    template.software?.name,
    template.softwareCustom,
    jsonEncode(template.images.map((image) => image.toJson()).toList()),
    jsonEncode(
      template.materials.map((material) => material.toJson()).toList(),
    ),
    template.createdAt.toIso8601String(),
    template.updatedAt.toIso8601String(),
  ];

  Future<List<StudioTemplate>> allTemplates() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_templates_table ORDER BY updated_at DESC, id DESC',
        )
        .get();
    return rows.map((row) => StudioTemplate.fromRow(row.data)).toList();
  }

  Future<StudioTemplate?> getTemplate(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_templates_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return StudioTemplate.fromRow(rows.single.data);
  }

  Future<int> insertTemplate(StudioTemplate template) async {
    final DateTime now = DateTime.now();
    final StudioTemplate stored = template.copyWith(
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(
      _templateColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_templates_table '
      '(${_templateColumns.join(', ')}) VALUES ($placeholders)',
      _templateValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(action: 'created', section: 'template', target: template.name);
    _bump();
    return id;
  }

  Future<void> updateTemplate(StudioTemplate template) async {
    final int? id = template.id;
    if (id == null) {
      throw ArgumentError('Cannot update a template without an id.');
    }
    final StudioTemplate stored = template.copyWith(updatedAt: DateTime.now());
    final String assignments = _templateColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_templates_table SET $assignments WHERE id = ?',
      [..._templateValues(stored), id],
    );
    await _log(action: 'updated', section: 'template', target: template.name);
    _bump();
  }

  Future<void> deleteTemplate(int id) async {
    final StudioTemplate? template = await getTemplate(id);
    await database.customStatement(
      'DELETE FROM studio_templates_table WHERE id = ?',
      [id],
    );
    if (template != null) {
      for (final CharacterImage image in template.images) {
        if (image.isLocal) {
          await deleteLocalTemplateFile(image.path);
        }
      }
      await _log(action: 'deleted', section: 'template', target: template.name);
    }
    _bump();
  }

  /// Folder that holds the templates' local images.
  Future<Directory> templatesDirectory() async {
    final Directory dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'studio_templates'),
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies [source] into the templates folder and returns the
  /// file name to store on the template.
  Future<String> storeLocalTemplateFile(File source, String fileName) async {
    final Directory dir = await templatesDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await source.copy(p.join(dir.path, name));
    return name;
  }

  /// Stores raw bytes as a local template file and returns the
  /// stored file name. The picker's bytes fallback: on Android the
  /// file picker can return a content URI it cannot resolve to a
  /// path (`PlatformFile.path == null`), and then the bytes
  /// (`withData: true`) are the only copy of the file.
  Future<String> storeLocalTemplateBytes(
    Uint8List bytes,
    String fileName,
  ) async {
    final Directory dir = await templatesDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await File(p.join(dir.path, name)).writeAsBytes(bytes);
    return name;
  }

  /// The local template file for [fileName], if it still exists.
  Future<File?> localTemplateFile(String fileName) async {
    final File file = File(p.join((await templatesDirectory()).path, fileName));
    return file.existsSync() ? file : null;
  }

  /// Deletes a local template file; never throws (a missing file
  /// is already gone).
  Future<void> deleteLocalTemplateFile(String fileName) async {
    try {
      final File? file = await localTemplateFile(fileName);
      await file?.delete();
    } on FileSystemException {
      return;
    }
  }

  // ---------------------------------------------------------- custom types

  /// The user-created commission types, A–Z. Names are unique;
  /// inserting a name that already exists (case-insensitive)
  /// returns the existing row's id.
  Future<List<String>> allCustomTypes() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT name FROM studio_custom_types_table ORDER BY name COLLATE NOCASE ASC, id ASC',
        )
        .get();
    return rows.map((row) => row.read<String>('name')).toList();
  }

  Future<int> insertCustomType(String name) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('A custom type needs a name.');
    }
    // SQLite's UNIQUE is case-sensitive, so check first with
    // NOCASE — otherwise 'YCH' and 'ych' would be two rows and
    // the lookup below would find both.
    final List<QueryRow> existing = await database
        .customSelect(
          'SELECT id FROM studio_custom_types_table WHERE name = ? COLLATE NOCASE',
          variables: [Variable.withString(trimmed)],
        )
        .get();
    if (existing.isNotEmpty) {
      return existing.single.read<int>('id');
    }
    await database.customStatement(
      'INSERT INTO studio_custom_types_table (name, created_at) '
      'VALUES (?, ?)',
      [trimmed, DateTime.now().toIso8601String()],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    await _log(action: 'created', section: 'custom-type', target: trimmed);
    _bump();
    return row.read<int>('id');
  }

  Future<void> deleteCustomType(String name) async {
    final List<String> existing = await allCustomTypes();
    await database.customStatement(
      'DELETE FROM studio_custom_types_table WHERE name = ? COLLATE NOCASE',
      [name],
    );
    if (existing.any(
      (type) => type.toLowerCase() == name.trim().toLowerCase(),
    )) {
      await _log(
        action: 'deleted',
        section: 'custom-type',
        target: name.trim(),
      );
    }
    _bump();
  }

  // ------------------------------------------------------------- materials

  static const List<String> _materialColumns = [
    'name',
    'category',
    'images',
    'tags',
    'price',
    'currency',
    'provider',
    'provider_contact_id',
    'link',
    'contact',
    'stock',
    'created_at',
    'updated_at',
  ];

  List<Object?> _materialValues(StudioMaterial material) => [
    material.name,
    material.category,
    jsonEncode(material.images.map((image) => image.toJson()).toList()),
    jsonEncode(material.tags),
    material.price,
    material.currency.code,
    material.provider,
    material.providerContactId,
    material.link,
    material.contact,
    material.stock,
    material.createdAt.toIso8601String(),
    material.updatedAt.toIso8601String(),
  ];

  Future<List<StudioMaterial>> allMaterials({
    String? category,
    String? provider,
  }) async {
    final List<String> conditions = [];
    final List<Object?> variables = [];
    if (category != null && category.isNotEmpty) {
      conditions.add('category = ?');
      variables.add(category);
    }
    if (provider != null && provider.isNotEmpty) {
      conditions.add('provider = ?');
      variables.add(provider);
    }
    final String where = conditions.isEmpty
        ? ''
        : ' WHERE ${conditions.join(' AND ')}';
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_materials_table$where '
          'ORDER BY name COLLATE NOCASE ASC, id ASC',
          variables: variables.map(Variable.new).toList(),
        )
        .get();
    return rows.map((row) => StudioMaterial.fromRow(row.data)).toList();
  }

  Future<StudioMaterial?> getMaterial(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_materials_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return StudioMaterial.fromRow(rows.single.data);
  }

  /// The materials bought from one provider contact — what the
  /// provider contact detail shows, A–Z. The free-text provider
  /// name stays the display fallback; only materials whose
  /// [StudioMaterial.providerContactId] is this contact are
  /// listed here.
  Future<List<StudioMaterial>> materialsByProviderContact(int contactId) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_materials_table '
          'WHERE provider_contact_id = ? '
          'ORDER BY name COLLATE NOCASE ASC, id ASC',
          variables: [Variable.withInt(contactId)],
        )
        .get();
    return rows.map((row) => StudioMaterial.fromRow(row.data)).toList();
  }

  Future<int> insertMaterial(StudioMaterial material) async {
    final DateTime now = DateTime.now();
    final StudioMaterial stored = material.copyWith(
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(
      _materialColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_materials_table '
      '(${_materialColumns.join(', ')}) VALUES ($placeholders)',
      _materialValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(action: 'created', section: 'material', target: material.name);
    _bump();
    return id;
  }

  Future<void> updateMaterial(StudioMaterial material) async {
    final int? id = material.id;
    if (id == null) {
      throw ArgumentError('Cannot update a material without an id.');
    }
    final StudioMaterial stored = material.copyWith(updatedAt: DateTime.now());
    final String assignments = _materialColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_materials_table SET $assignments WHERE id = ?',
      [..._materialValues(stored), id],
    );
    await _log(action: 'updated', section: 'material', target: material.name);
    _bump();
  }

  /// Changes only the stock count (no activity entry — taking a
  /// sheet of paper is not history worth keeping).
  Future<void> setMaterialStock(StudioMaterial material, int stock) async {
    final int? id = material.id;
    if (id == null) {
      throw ArgumentError('Cannot update a material without an id.');
    }
    await database.customStatement(
      'UPDATE studio_materials_table SET stock = ?, updated_at = ? '
      'WHERE id = ?',
      [stock, DateTime.now().toIso8601String(), id],
    );
    _bump();
  }

  Future<void> deleteMaterial(int id) async {
    final StudioMaterial? material = await getMaterial(id);
    await database.customStatement(
      'DELETE FROM studio_materials_table WHERE id = ?',
      [id],
    );
    if (material != null) {
      for (final CharacterImage image in material.images) {
        if (image.isLocal) {
          await deleteLocalMaterialFile(image.path);
        }
      }
      await _log(action: 'deleted', section: 'material', target: material.name);
    }
    _bump();
  }

  /// Folder that holds the materials' local images.
  Future<Directory> materialsDirectory() async {
    final Directory dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'studio_materials'),
    );
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies [source] into the materials folder and returns the
  /// file name to store on the material.
  Future<String> storeLocalMaterialFile(File source, String fileName) async {
    final Directory dir = await materialsDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await source.copy(p.join(dir.path, name));
    return name;
  }

  /// Writes [bytes] into the materials folder and returns the
  /// file name to store on the material — the fallback when the
  /// picker returns a file without a readable path (Android
  /// content URIs, e.g. picking from Google Photos), mirroring
  /// [storeLocalReferenceBytes].
  Future<String> storeLocalMaterialFileBytes(
    Uint8List bytes,
    String fileName,
  ) async {
    final Directory dir = await materialsDirectory();
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await File(p.join(dir.path, name)).writeAsBytes(bytes);
    return name;
  }

  /// The local material file for [fileName], if it still exists.
  Future<File?> localMaterialFile(String fileName) async {
    final File file = File(p.join((await materialsDirectory()).path, fileName));
    return file.existsSync() ? file : null;
  }

  /// Deletes a local material file; never throws (a missing file
  /// is already gone).
  Future<void> deleteLocalMaterialFile(String fileName) async {
    try {
      final File? file = await localMaterialFile(fileName);
      await file?.delete();
    } on FileSystemException {
      return;
    }
  }

  // -------------------------------------------- material categories

  /// The user-created material categories, A–Z. Deleting a
  /// category only removes it from the list — materials that used
  /// it keep their category string (see [StudioMaterial]).
  Future<List<String>> allMaterialCategories() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT name FROM studio_material_categories_table '
          'ORDER BY name COLLATE NOCASE ASC, id ASC',
        )
        .get();
    return rows.map((row) => row.read<String>('name')).toList();
  }

  Future<int> insertMaterialCategory(String name) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('A category needs a name.');
    }
    // Same case-sensitivity note as [insertCustomType]: check
    // first with NOCASE.
    final List<QueryRow> existing = await database
        .customSelect(
          'SELECT id FROM studio_material_categories_table '
          'WHERE name = ? COLLATE NOCASE',
          variables: [Variable.withString(trimmed)],
        )
        .get();
    if (existing.isNotEmpty) {
      return existing.single.read<int>('id');
    }
    await database.customStatement(
      'INSERT INTO studio_material_categories_table '
      '(name, created_at) VALUES (?, ?)',
      [trimmed, DateTime.now().toIso8601String()],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    await _log(
      action: 'created',
      section: 'material-category',
      target: trimmed,
    );
    _bump();
    return row.read<int>('id');
  }

  Future<void> renameMaterialCategory(String oldName, String newName) async {
    final String trimmed = newName.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('A category needs a name.');
    }
    await database.customStatement(
      'UPDATE studio_material_categories_table SET name = ? '
      'WHERE name = ? COLLATE NOCASE',
      [trimmed, oldName],
    );
    // Materials keep following the category by name.
    await database.customStatement(
      'UPDATE studio_materials_table SET category = ? WHERE category = ?',
      [trimmed, oldName],
    );
    await _log(
      action: 'updated',
      section: 'material-category',
      target: trimmed,
      detail: 'Renamed from $oldName',
    );
    _bump();
  }

  Future<void> deleteMaterialCategory(String name) async {
    final List<String> existing = await allMaterialCategories();
    await database.customStatement(
      'DELETE FROM studio_material_categories_table '
      'WHERE name = ? COLLATE NOCASE',
      [name],
    );
    if (existing.any(
      (category) => category.toLowerCase() == name.trim().toLowerCase(),
    )) {
      await _log(
        action: 'deleted',
        section: 'material-category',
        target: name.trim(),
      );
    }
    _bump();
  }

  // --------------------------------------------------------------- quotes

  static const List<String> _quoteColumns = [
    'work_id',
    'kind',
    'currency',
    'base_label',
    'base_amount',
    'services',
    'materials',
    'rush_type',
    'rush_value',
    'shipping',
    'created_at',
    'updated_at',
  ];

  List<Object?> _quoteValues(StudioQuote quote) => [
    quote.workId,
    quote.kind,
    quote.currency,
    quote.baseLabel,
    quote.baseAmount,
    jsonEncode(quote.services.map((line) => line.toJson()).toList()),
    jsonEncode(quote.materials.map((line) => line.toJson()).toList()),
    quote.rushType,
    quote.rushValue,
    quote.shipping,
    quote.createdAt.toIso8601String(),
    quote.updatedAt.toIso8601String(),
  ];

  Future<List<StudioQuote>> allQuotes({int? workId}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          workId == null
              ? 'SELECT * FROM studio_quotes_table ORDER BY updated_at DESC, id DESC'
              : 'SELECT * FROM studio_quotes_table WHERE work_id = ? '
                    'ORDER BY updated_at DESC, id DESC',
          variables: workId == null ? [] : [Variable.withInt(workId)],
        )
        .get();
    return rows.map((row) => StudioQuote.fromRow(row.data)).toList();
  }

  Future<StudioQuote?> getQuote(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_quotes_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return StudioQuote.fromRow(rows.single.data);
  }

  Future<int> insertQuote(StudioQuote quote) async {
    final DateTime now = DateTime.now();
    final StudioQuote stored = quote.copyWith(createdAt: now, updatedAt: now);
    final String placeholders = List.filled(
      _quoteColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO studio_quotes_table (${_quoteColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _quoteValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(
      action: 'created',
      section: 'quote',
      target: quote.baseLabel.isEmpty ? 'Price estimate' : quote.baseLabel,
    );
    _bump();
    return id;
  }

  Future<void> updateQuote(StudioQuote quote) async {
    final int? id = quote.id;
    if (id == null) {
      throw ArgumentError('Cannot update a quote without an id.');
    }
    final StudioQuote stored = quote.copyWith(updatedAt: DateTime.now());
    final String assignments = _quoteColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE studio_quotes_table SET $assignments WHERE id = ?',
      [..._quoteValues(stored), id],
    );
    await _log(
      action: 'updated',
      section: 'quote',
      target: quote.baseLabel.isEmpty ? 'Price estimate' : quote.baseLabel,
    );
    _bump();
  }

  Future<void> deleteQuote(int id) async {
    final StudioQuote? quote = await getQuote(id);
    await database.customStatement(
      'DELETE FROM studio_quotes_table WHERE id = ?',
      [id],
    );
    if (quote != null) {
      await _log(
        action: 'deleted',
        section: 'quote',
        target: quote.baseLabel.isEmpty ? 'Price estimate' : quote.baseLabel,
      );
    }
    _bump();
  }

  // ------------------------------------------ depicted characters

  static const List<String> _depictedCharacterColumns = [
    'name',
    'franchise',
    'image',
    'owner_contact_id',
    'kind',
    'created_at',
  ];

  List<Object?> _depictedCharacterValues(DepictedCharacter character) => [
    character.name,
    character.franchise,
    jsonEncode(character.image.toJson()),
    character.ownerContactId,
    character.kind.name,
    character.createdAt.toIso8601String(),
  ];

  /// All saved depicted characters — the reusable list the
  /// manual editor searches. [query] matches name or franchise
  /// (every word, case-insensitive); [kind] limits to fan art or
  /// YCH. Newest first.
  Future<List<DepictedCharacter>> allDepictedCharacters({
    String? query,
    DepictedCharacterKind? kind,
  }) async {
    final List<String> conditions = [];
    final List<Object?> variables = [];
    if (kind != null) {
      conditions.add('kind = ?');
      variables.add(kind.name);
    }
    final String trimmed = (query ?? '').trim().toLowerCase();
    if (trimmed.isNotEmpty) {
      for (final String word in trimmed.split(RegExp(r'\s+'))) {
        conditions.add('(LOWER(name) LIKE ? OR LOWER(franchise) LIKE ?)');
        variables.add('%$word%');
        variables.add('%$word%');
      }
    }
    final String where = conditions.isEmpty
        ? ''
        : ' WHERE ${conditions.join(' AND ')}';
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM depicted_characters$where '
          'ORDER BY created_at DESC, id DESC',
          variables: variables.map(Variable.new).toList(),
        )
        .get();
    return rows.map((row) => DepictedCharacter.fromRow(row.data)).toList();
  }

  Future<DepictedCharacter?> getDepictedCharacter(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM depicted_characters WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return DepictedCharacter.fromRow(rows.single.data);
  }

  /// Inserts [character] and returns its new id.
  Future<int> insertDepictedCharacter(DepictedCharacter character) async {
    final DepictedCharacter stored = character.copyWith(
      createdAt: DateTime.now(),
    );
    final String placeholders = List.filled(
      _depictedCharacterColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO depicted_characters '
      '(${_depictedCharacterColumns.join(', ')}) VALUES ($placeholders)',
      _depictedCharacterValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(
      action: 'created',
      section: 'depicted-character',
      target: character.name,
    );
    _bump();
    return id;
  }

  Future<void> updateDepictedCharacter(DepictedCharacter character) async {
    final int? id = character.id;
    if (id == null) {
      throw ArgumentError('Cannot update a depicted character without an id.');
    }
    final String assignments = _depictedCharacterColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE depicted_characters SET $assignments WHERE id = ?',
      [..._depictedCharacterValues(character), id],
    );
    await _log(
      action: 'updated',
      section: 'depicted-character',
      target: character.name,
    );
    _bump();
  }

  /// Deletes the character and its manual-work links.
  Future<void> deleteDepictedCharacter(int id) async {
    final DepictedCharacter? character = await getDepictedCharacter(id);
    await database.customStatement(
      'DELETE FROM manual_work_characters WHERE character_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM depicted_characters WHERE id = ?',
      [id],
    );
    if (character != null) {
      await _log(
        action: 'deleted',
        section: 'depicted-character',
        target: character.name,
      );
    }
    _bump();
  }

  /// The characters depicted in one manual work, in the order
  /// they were added. Join rows whose character was deleted
  /// since are skipped, never thrown on.
  Future<List<DepictedCharacter>> depictedCharactersForManual(
    int manualId,
  ) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT character_id FROM manual_work_characters '
          'WHERE manual_id = ? ORDER BY position ASC, id ASC',
          variables: [Variable.withInt(manualId)],
        )
        .get();
    final List<DepictedCharacter> characters = [];
    for (final QueryRow row in rows) {
      final DepictedCharacter? character = await getDepictedCharacter(
        row.read<int>('character_id'),
      );
      if (character != null) characters.add(character);
    }
    return characters;
  }

  /// The depicted characters owned by one contact — what the
  /// contact detail shows (thumbnail + name + franchise).
  /// Newest first.
  Future<List<DepictedCharacter>> depictedCharactersForOwner(
    int contactId,
  ) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM depicted_characters WHERE owner_contact_id = ? '
          'ORDER BY created_at DESC, id DESC',
          variables: [Variable.withInt(contactId)],
        )
        .get();
    return rows.map((row) => DepictedCharacter.fromRow(row.data)).toList();
  }

  /// Links [characterId] to [manualId] at the end of its list.
  /// A no-op when it is already linked (the join is unique on
  /// the pair).
  Future<void> linkDepictedCharacter(int manualId, int characterId) async {
    final List<QueryRow> existing = await database
        .customSelect(
          'SELECT manual_id FROM manual_work_characters '
          'WHERE manual_id = ? AND character_id = ?',
          variables: [
            Variable.withInt(manualId),
            Variable.withInt(characterId),
          ],
        )
        .get();
    final QueryRow row = await database
        .customSelect(
          'SELECT COALESCE(MAX(position), -1) + 1 AS next '
          'FROM manual_work_characters WHERE manual_id = ?',
          variables: [Variable.withInt(manualId)],
        )
        .getSingle();
    await database.customStatement(
      'INSERT OR IGNORE INTO manual_work_characters '
      '(manual_id, character_id, position) VALUES (?, ?, ?)',
      [manualId, characterId, row.read<int>('next')],
    );
    if (existing.isEmpty) {
      final DepictedCharacter? character = await getDepictedCharacter(
        characterId,
      );
      final ManualPublishedWork? manual = await getManualPublished(manualId);
      await _log(
        action: 'updated',
        section: 'depicted-character',
        target: character?.name ?? 'Depicted character',
        detail: manual == null ? 'Linked' : 'Linked to ${manual.title}',
      );
    }
    _bump();
  }

  Future<void> unlinkDepictedCharacter(int manualId, int characterId) async {
    final List<QueryRow> existing = await database
        .customSelect(
          'SELECT manual_id FROM manual_work_characters '
          'WHERE manual_id = ? AND character_id = ?',
          variables: [
            Variable.withInt(manualId),
            Variable.withInt(characterId),
          ],
        )
        .get();
    await database.customStatement(
      'DELETE FROM manual_work_characters '
      'WHERE manual_id = ? AND character_id = ?',
      [manualId, characterId],
    );
    if (existing.isNotEmpty) {
      final DepictedCharacter? character = await getDepictedCharacter(
        characterId,
      );
      final ManualPublishedWork? manual = await getManualPublished(manualId);
      await _log(
        action: 'updated',
        section: 'depicted-character',
        target: character?.name ?? 'Depicted character',
        detail: manual == null ? 'Unlinked' : 'Unlinked from ${manual.title}',
      );
    }
    _bump();
  }

  /// Replaces a manual work's depicted characters with
  /// [characterIds], in the given order.
  Future<void> setDepictedCharactersForManual(
    int manualId,
    List<int> characterIds,
  ) async {
    await database.customStatement(
      'DELETE FROM manual_work_characters WHERE manual_id = ?',
      [manualId],
    );
    for (int i = 0; i < characterIds.length; i++) {
      await database.customStatement(
        'INSERT OR IGNORE INTO manual_work_characters '
        '(manual_id, character_id, position) VALUES (?, ?, ?)',
        [manualId, characterIds[i], i],
      );
    }
    final ManualPublishedWork? manual = await getManualPublished(manualId);
    if (manual != null) {
      await _log(
        action: 'updated',
        section: 'manual',
        target: manual.title,
        detail: 'Depicted characters',
      );
    }
    _bump();
  }

  // ---------------------------------------------------------- feed marks

  // NOTE: the published-post marks live in `studio_published_table`
  // ([getMark]/[setMark]); the feed marks below live in their own
  // `feed_marks` table and carry the `Feed` prefix so the two can
  // never be confused.

  static const List<String> _feedMarkColumns = [
    'key',
    'favorite',
    'watch_later',
    'read',
    'saved',
    'nsfw',
    'content',
    'custom_tags',
    'notes',
    'title',
    'feed_title',
    'image_url',
    'updated_at',
  ];

  List<Object?> _feedMarkValues(FeedMark mark) => [
    mark.key,
    if (mark.favorite) 1 else 0,
    if (mark.watchLater) 1 else 0,
    if (mark.read) 1 else 0,
    if (mark.saved) 1 else 0,
    if (mark.nsfw) 1 else 0,
    mark.content,
    jsonEncode(mark.customTags),
    mark.notes,
    mark.title,
    mark.feedTitle,
    mark.imageUrl,
    mark.updatedAt.toIso8601String(),
  ];

  /// The mark on one feed item or journal entry, if any.
  Future<FeedMark?> getFeedMark(String key) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM feed_marks WHERE key = ?',
          variables: [Variable.withString(key)],
        )
        .get();
    if (rows.isEmpty) return null;
    return FeedMark.fromRow(rows.single.data);
  }

  /// Saves [mark] whole (insert or replace). Prefer
  /// [setFeedMarkFields] when only one flag changes.
  Future<void> setFeedMark(FeedMark mark) async {
    final FeedMark stored = mark.copyWith(updatedAt: DateTime.now());
    if (stored.isEmpty) {
      await clearFeedMark(stored.key);
      return;
    }
    final String placeholders = List.filled(
      _feedMarkColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT OR REPLACE INTO feed_marks '
      '(${_feedMarkColumns.join(', ')}) VALUES ($placeholders)',
      _feedMarkValues(stored),
    );
    _bump();
  }

  /// Changes only the given fields of one item's mark, keeping
  /// the rest. A mark with nothing left (no flag, no tags, no
  /// notes) is deleted instead of kept empty. [saved] is a
  /// flag like the others — turning it off also drops the
  /// stored [content] snapshot, so an un-downloaded item does
  /// not keep a stale offline copy.
  Future<void> setFeedMarkFields(
    String key, {
    bool? favorite,
    bool? watchLater,
    bool? read,
    bool? saved,
    bool? nsfw,
    String? content,
    List<String>? customTags,
    String? notes,
    String? title,
    String? feedTitle,
    String? imageUrl,
  }) async {
    final FeedMark existing = await getFeedMark(key) ?? FeedMark(key: key);
    final FeedMark updated = existing.copyWith(
      favorite: favorite ?? existing.favorite,
      watchLater: watchLater ?? existing.watchLater,
      read: read ?? existing.read,
      saved: saved ?? existing.saved,
      nsfw: nsfw ?? existing.nsfw,
      content: content ?? existing.content,
      clearContent: saved == false,
      customTags: customTags ?? existing.customTags,
      notes: notes ?? existing.notes,
      title: title ?? existing.title,
      feedTitle: feedTitle ?? existing.feedTitle,
      imageUrl: imageUrl ?? existing.imageUrl,
    );
    await setFeedMark(updated);
  }

  /// Removes an item's mark entirely.
  Future<void> clearFeedMark(String key) async {
    await database.customStatement('DELETE FROM feed_marks WHERE key = ?', [
      key,
    ]);
    _bump();
  }

  Future<List<FeedMark>> _feedMarksWhere(String condition) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM feed_marks WHERE $condition '
          'ORDER BY updated_at DESC, key DESC',
        )
        .get();
    return rows.map((row) => FeedMark.fromRow(row.data)).toList();
  }

  /// All favorited feed items and journals (Feeds Favorites).
  Future<List<FeedMark>> listFavoriteFeedMarks() =>
      _feedMarksWhere('favorite = 1');

  /// All Watch Later feed items and journals.
  Future<List<FeedMark>> listWatchLaterFeedMarks() =>
      _feedMarksWhere('watch_later = 1');

  /// All read feed items and journals (Feeds History).
  Future<List<FeedMark>> listReadFeedMarks() => _feedMarksWhere('read = 1');

  /// All downloaded feed items and wiki articles (Saved):
  /// `saved = 1`, newest download first — the row survives
  /// even with no other flag, so a download is findable here
  /// after its heart or Watch Later flag is removed.
  Future<List<FeedMark>> listSavedFeedMarks() => _feedMarksWhere('saved = 1');

  Future<List<FeedMark>> listNsfwFeedMarks() => _feedMarksWhere('nsfw = 1');

  /// Marks whose custom tags, notes, title or feed title match
  /// [query] (every word, case-insensitive) — the Feeds search
  /// alongside the live feed's own title/feed match.
  Future<List<FeedMark>> searchFeedMarks(String query) async {
    final String trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return const [];
    final List<String> conditions = [];
    final List<Object?> variables = [];
    for (final String word in trimmed.split(RegExp(r'\s+'))) {
      final String escaped = word.replaceAll('%', r'\%').replaceAll('_', r'\_');
      conditions.add(
        '(LOWER(custom_tags) LIKE ? ESCAPE \'\\\' '
        'OR LOWER(notes) LIKE ? ESCAPE \'\\\' '
        'OR LOWER(title) LIKE ? ESCAPE \'\\\' '
        'OR LOWER(feed_title) LIKE ? ESCAPE \'\\\')',
      );
      variables.addAll([
        '%$escaped%',
        '%$escaped%',
        '%$escaped%',
        '%$escaped%',
      ]);
    }
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM feed_marks '
          'WHERE ${conditions.join(' AND ')} ORDER BY updated_at DESC, key DESC',
          variables: variables.map(Variable.new).toList(),
        )
        .get();
    return rows.map((row) => FeedMark.fromRow(row.data)).toList();
  }

  // ---------------------------------------------------------- custom wikis

  /// All user-added wikis (Part C), oldest first — the search
  /// chips list them after the built-ins.
  Future<List<CustomWiki>> allCustomWikis() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM custom_wikis ORDER BY created_at ASC, id ASC',
        )
        .get();
    return rows.map((row) => CustomWiki.fromRow(row.data)).toList();
  }

  /// Adds a user wiki (name + `api.php` URL + article base
  /// URL) and returns it with its row id. The caller validates
  /// the URLs are non-empty; the search itself fails per-wiki
  /// (as a card) when an added wiki does not answer.
  Future<CustomWiki> addCustomWiki({
    required String name,
    required String apiUrl,
    required String articleUrl,
    bool supportsExtracts = true,
  }) async {
    final DateTime now = DateTime.now();
    final int id = await database.customInsert(
      'INSERT INTO custom_wikis '
      '(name, api_url, article_url, supports_extracts, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      variables: [
        Variable.withString(name.trim()),
        Variable.withString(apiUrl.trim()),
        Variable.withString(articleUrl.trim()),
        Variable.withInt(supportsExtracts ? 1 : 0),
        Variable.withString(now.toIso8601String()),
      ],
    );
    _bump();
    return CustomWiki(
      id: id,
      name: name.trim(),
      apiUrl: apiUrl.trim(),
      articleUrl: articleUrl.trim(),
      supportsExtracts: supportsExtracts,
      createdAt: now,
    );
  }

  /// Removes a user-added wiki (its search results go with it
  /// — saved articles keep their marks, they just lose their
  /// wiki from the chips).
  Future<void> deleteCustomWiki(int id) async {
    await database.customStatement('DELETE FROM custom_wikis WHERE id = ?', [
      id,
    ]);
    _bump();
  }

  // ----------------------------------------------------- artist requests

  static const List<String> _artistRequestColumns = [
    'artist_contact_id',
    'description',
    'tags',
    // Quoted: REFERENCES is a reserved word in SQLite.
    '"references"',
    'character_ids',
    'agreed_date',
    'status',
    'delivered_link',
    'delivered_file',
    'created_at',
    'updated_at',
  ];

  List<Object?> _artistRequestValues(ArtistRequest request) => [
    request.artistContactId,
    request.description,
    jsonEncode(request.tags),
    jsonEncode(request.references),
    jsonEncode(request.characterIds),
    request.agreedDate?.toIso8601String(),
    request.status.name,
    request.deliveredLink,
    request.deliveredFile,
    request.createdAt.toIso8601String(),
    request.updatedAt.toIso8601String(),
  ];

  /// All outgoing requests, optionally limited to one artist
  /// contact and/or one status. Newest first.
  Future<List<ArtistRequest>> allArtistRequests({
    int? artistContactId,
    ArtistRequestStatus? status,
  }) async {
    final List<String> conditions = [];
    final List<Object?> variables = [];
    if (artistContactId != null) {
      conditions.add('artist_contact_id = ?');
      variables.add(artistContactId);
    }
    if (status != null) {
      conditions.add('status = ?');
      variables.add(status.name);
    }
    final String where = conditions.isEmpty
        ? ''
        : ' WHERE ${conditions.join(' AND ')}';
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM artist_requests$where ORDER BY updated_at DESC, id DESC',
          variables: variables.map(Variable.new).toList(),
        )
        .get();
    return rows.map((row) => ArtistRequest.fromRow(row.data)).toList();
  }

  /// The requests made to one artist contact — the "Artist
  /// Request" section of the artist contact detail, pending and
  /// delivered. Newest first.
  Future<List<ArtistRequest>> artistRequestsForContact(int artistContactId) =>
      allArtistRequests(artistContactId: artistContactId);

  Future<ArtistRequest?> getArtistRequest(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM artist_requests WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return ArtistRequest.fromRow(rows.single.data);
  }

  /// Inserts [request] and returns its new id.
  Future<int> insertArtistRequest(ArtistRequest request) async {
    final DateTime now = DateTime.now();
    final ArtistRequest stored = request.copyWith(
      createdAt: now,
      updatedAt: now,
    );
    final String placeholders = List.filled(
      _artistRequestColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO artist_requests '
      '(${_artistRequestColumns.join(', ')}) VALUES ($placeholders)',
      _artistRequestValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(
      action: 'created',
      section: 'artist-request',
      target: request.description.isEmpty
          ? 'Request to artist'
          : request.description,
    );
    _bump();
    return id;
  }

  Future<void> updateArtistRequest(ArtistRequest request) async {
    final int? id = request.id;
    if (id == null) {
      throw ArgumentError('Cannot update an artist request without an id.');
    }
    final ArtistRequest stored = request.copyWith(updatedAt: DateTime.now());
    final String assignments = _artistRequestColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE artist_requests SET $assignments WHERE id = ?',
      [..._artistRequestValues(stored), id],
    );
    await _log(
      action: 'updated',
      section: 'artist-request',
      target: request.description.isEmpty
          ? 'Request to artist'
          : request.description,
    );
    _bump();
  }

  /// Marks [request] delivered (or back to pending) — the
  /// delivered link/file travels on the request itself.
  Future<void> setArtistRequestStatus(
    ArtistRequest request,
    ArtistRequestStatus status,
  ) async {
    final int? id = request.id;
    if (id == null) {
      throw ArgumentError('Cannot update an artist request without an id.');
    }
    await database.customStatement(
      'UPDATE artist_requests SET status = ?, updated_at = ? WHERE id = ?',
      [status.name, DateTime.now().toIso8601String(), id],
    );
    await _log(
      action: 'status',
      section: 'artist-request',
      target: request.description.isEmpty
          ? 'Request to artist'
          : request.description,
      detail: status.label,
    );
    _bump();
  }

  Future<void> deleteArtistRequest(int id) async {
    final ArtistRequest? request = await getArtistRequest(id);
    await database.customStatement('DELETE FROM artist_requests WHERE id = ?', [
      id,
    ]);
    if (request != null) {
      await _log(
        action: 'deleted',
        section: 'artist-request',
        target: request.description.isEmpty
            ? 'Request to artist'
            : request.description,
      );
    }
    _bump();
  }

  /// The overdue outgoing requests: an agreed date before today
  /// and still not delivered ([ArtistRequest.isOverdue] is the
  /// same rule for one row). Oldest agreed date first.
  Future<List<ArtistRequest>> listOverdueArtistRequests() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM artist_requests '
          'WHERE agreed_date IS NOT NULL '
          "AND date(agreed_date) < date('now', 'localtime') "
          "AND status != 'delivered' ORDER BY agreed_date ASC, id ASC",
        )
        .get();
    return rows.map((row) => ArtistRequest.fromRow(row.data)).toList();
  }

  // ---------------------------------------------------------- lore entries

  static const List<String> _loreEntryColumns = [
    'title',
    'blocks',
    'linked_entities',
    'source',
    'source_url',
    'created_at',
    'updated_at',
  ];

  List<Object?> _loreEntryValues(LoreEntry entry) => [
    entry.title,
    journalBlocksToJson(entry.blocks),
    jsonEncode(entry.linkedEntities.map((entity) => entity.toJson()).toList()),
    entry.source.name,
    entry.sourceUrl,
    entry.createdAt.toIso8601String(),
    entry.updatedAt.toIso8601String(),
  ];

  /// All lore entries, newest first. [source] limits to local /
  /// imported / link entries.
  Future<List<LoreEntry>> allLoreEntries({LoreSource? source}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          source == null
              ? 'SELECT * FROM lore_entries ORDER BY updated_at DESC, id DESC'
              : 'SELECT * FROM lore_entries WHERE source = ? '
                    'ORDER BY updated_at DESC, id DESC',
          variables: source == null ? [] : [Variable.withString(source.name)],
        )
        .get();
    return rows.map((row) => LoreEntry.fromRow(row.data)).toList();
  }

  /// The most recently updated lore entries, newest first.
  Future<List<LoreEntry>> recentLoreEntries({int limit = 10}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM lore_entries ORDER BY updated_at DESC, id DESC LIMIT ?',
          variables: [Variable.withInt(limit)],
        )
        .get();
    return rows.map((row) => LoreEntry.fromRow(row.data)).toList();
  }

  Future<LoreEntry?> getLoreEntry(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM lore_entries WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    return LoreEntry.fromRow(rows.single.data);
  }

  /// Inserts [entry] and returns its new id.
  Future<int> insertLoreEntry(LoreEntry entry) async {
    final DateTime now = DateTime.now();
    final LoreEntry stored = entry.copyWith(createdAt: now, updatedAt: now);
    final String placeholders = List.filled(
      _loreEntryColumns.length,
      '?',
    ).join(', ');
    await database.customStatement(
      'INSERT INTO lore_entries (${_loreEntryColumns.join(', ')}) '
      'VALUES ($placeholders)',
      _loreEntryValues(stored),
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    final int id = row.read<int>('id');
    await _log(action: 'created', section: 'lore', target: entry.title);
    _bump();
    return id;
  }

  Future<void> updateLoreEntry(LoreEntry entry) async {
    final int? id = entry.id;
    if (id == null) {
      throw ArgumentError('Cannot update a lore entry without an id.');
    }
    final LoreEntry stored = entry.copyWith(updatedAt: DateTime.now());
    final String assignments = _loreEntryColumns
        .map((column) => '$column = ?')
        .join(', ');
    await database.customStatement(
      'UPDATE lore_entries SET $assignments WHERE id = ?',
      [..._loreEntryValues(stored), id],
    );
    await _log(action: 'updated', section: 'lore', target: entry.title);
    _bump();
  }

  Future<void> deleteLoreEntry(int id) async {
    final LoreEntry? entry = await getLoreEntry(id);
    await database.customStatement('DELETE FROM lore_entries WHERE id = ?', [
      id,
    ]);
    if (entry != null) {
      await _log(action: 'deleted', section: 'lore', target: entry.title);
    }
    _bump();
  }

  // ------------------------------------------------------------- activity

  Future<List<StudioActivity>> allActivity() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_history_table ORDER BY created_at DESC, id DESC',
        )
        .get();
    return rows.map((row) => StudioActivity.fromRow(row.data)).toList();
  }

  /// Empties the log (no entry is written for the clear itself).
  Future<void> clearActivity() async {
    await database.customStatement('DELETE FROM studio_history_table');
    _bump();
  }
}

/// §642: stored file names inside a draft's multi-items JSON,
/// parsed here so the repository does not import the upload
/// feature (which imports studio).
List<String> _multiItemFileNames(String raw) {
  if (raw.trim().isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is List) {
      return [
        for (final Object? item in decoded)
          if (item is Map && item['file_name'] is String)
            item['file_name'] as String,
      ];
    }
  } on FormatException {
    return const [];
  }
  return const [];
}
