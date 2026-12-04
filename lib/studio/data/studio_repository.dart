import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/activity.dart';
import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/draft.dart';
import 'package:e1547/studio/data/manual_published.dart';
import 'package:e1547/studio/data/material.dart';
import 'package:e1547/studio/data/medium.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/published.dart';
import 'package:e1547/studio/data/quote.dart';
import 'package:e1547/studio/data/reference.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:e1547/studio/data/template.dart';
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
          'SELECT * FROM studio_works_table$where ORDER BY updated_at DESC',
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
    }
    await database.customStatement(
      'DELETE FROM studio_references_table WHERE work_id = ?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM studio_notes_table WHERE work_id = ?',
      [id],
    );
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
    reference.createdAt.toIso8601String(),
  ];

  Future<List<StudioReference>> allReferences({int? workId}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          workId == null
              ? 'SELECT * FROM studio_references_table ORDER BY created_at DESC'
              : 'SELECT * FROM studio_references_table WHERE work_id = ? '
                    'ORDER BY created_at DESC',
          variables: workId == null ? [] : [Variable.withInt(workId)],
        )
        .get();
    return rows.map((row) => StudioReference.fromRow(row.data)).toList();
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
    'created_at',
    'updated_at',
  ];

  List<Object?> _noteValues(StudioNote note) => [
    note.title,
    note.body,
    note.workId,
    note.createdAt.toIso8601String(),
    note.updatedAt.toIso8601String(),
  ];

  Future<List<StudioNote>> allNotes({int? workId}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          workId == null
              ? 'SELECT * FROM studio_notes_table ORDER BY updated_at DESC'
              : 'SELECT * FROM studio_notes_table WHERE work_id = ? '
                    'ORDER BY updated_at DESC',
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
  }

  // ------------------------------------------------------- published marks

  /// The mark on one post, if any.
  Future<PublishedWorkMark?> getMark(String host, int postId) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_published_table '
          'WHERE host = ? AND post_id = ?',
          variables: [Variable.withString(host), Variable.withInt(postId)],
        )
        .get();
    if (rows.isEmpty) return null;
    return PublishedWorkMark.fromRow(rows.single.data);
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
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_published_table WHERE host = ?',
          variables: [Variable.withString(host)],
        )
        .get();
    final Map<int, PublishedWorkMark> marks = {};
    for (final QueryRow row in rows) {
      final PublishedWorkMark mark = PublishedWorkMark.fromRow(row.data);
      marks[mark.postId] = mark;
    }
    return marks;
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
    final PublishedWorkMark? existing = await getMark(host, postId);
    final bool flag = nsfw ?? existing?.nsfw ?? false;
    final StudioMedium? storedMedium = medium ?? existing?.medium;
    await database.customStatement(
      'INSERT OR REPLACE INTO studio_published_table '
      '(host, post_id, kind, marked_at, nsfw, medium) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        host,
        postId,
        kind.name,
        DateTime.now().toIso8601String(),
        if (flag) 1 else 0,
        storedMedium?.name,
      ],
    );
    await _log(
      action: 'marked',
      section: 'published',
      target: '#$postId on $host',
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
    await database.customStatement(
      'UPDATE studio_published_table SET medium = ? '
      'WHERE host = ? AND post_id = ?',
      [medium?.name, host, postId],
    );
    await _log(
      action: 'marked',
      section: 'published',
      target: '#$postId on $host',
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
    await database.customStatement(
      'UPDATE studio_published_table SET nsfw = ? '
      'WHERE host = ? AND post_id = ?',
      [if (nsfw) 1 else 0, host, postId],
    );
    await _log(
      action: 'marked',
      section: 'published',
      target: '#$postId on $host',
      detail: nsfw ? 'NSFW' : 'SFW',
    );
    _bump();
  }

  /// Removes a post's mark.
  Future<void> clearMark(String host, int postId) async {
    await database.customStatement(
      'DELETE FROM studio_published_table WHERE host = ? AND post_id = ?',
      [host, postId],
    );
    await _log(
      action: 'unmarked',
      section: 'published',
      target: '#$postId on $host',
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
    'created_at',
    'updated_at',
  ];

  List<Object?> _taskValues(StudioTask task) => [
    task.title,
    task.notes,
    task.dueDate?.toIso8601String(),
    task.reminderAt?.toIso8601String(),
    if (task.done) 1 else 0,
    task.workId,
    task.createdAt.toIso8601String(),
    task.updatedAt.toIso8601String(),
  ];

  Future<List<StudioTask>> allTasks() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_tasks_table ORDER BY '
          'done ASC, due_date IS NULL ASC, due_date ASC, updated_at DESC',
        )
        .get();
    return rows.map((row) => StudioTask.fromRow(row.data)).toList();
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

  Future<int> insertTask(StudioTask task) async {
    final DateTime now = DateTime.now();
    final StudioTask stored = task.copyWith(createdAt: now, updatedAt: now);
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
    final StudioTask stored = task.copyWith(updatedAt: DateTime.now());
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
    manual.createdAt.toIso8601String(),
  ];

  Future<List<ManualPublishedWork>> allManualPublished({
    PublishedWorkKind? kind,
  }) async {
    final List<QueryRow> rows = await database
        .customSelect(
          kind == null
              ? 'SELECT * FROM studio_manual_published_table '
                    'ORDER BY created_at DESC'
              : 'SELECT * FROM studio_manual_published_table '
                    'WHERE kind = ? ORDER BY created_at DESC',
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
    draft.createdAt.toIso8601String(),
    draft.updatedAt.toIso8601String(),
  ];

  Future<List<UploadDraft>> allDrafts() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_drafts_table ORDER BY updated_at DESC',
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
          'NULL AND scheduled_at <= ? ORDER BY scheduled_at ASC',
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
          'ORDER BY created_at DESC',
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
          'SELECT * FROM studio_templates_table ORDER BY updated_at DESC',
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
          'SELECT name FROM studio_custom_types_table ORDER BY name COLLATE NOCASE ASC',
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
    _bump();
    return row.read<int>('id');
  }

  Future<void> deleteCustomType(String name) async {
    await database.customStatement(
      'DELETE FROM studio_custom_types_table WHERE name = ? COLLATE NOCASE',
      [name],
    );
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
          'ORDER BY name COLLATE NOCASE ASC',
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
          'ORDER BY name COLLATE NOCASE ASC',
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
    _bump();
  }

  Future<void> deleteMaterialCategory(String name) async {
    await database.customStatement(
      'DELETE FROM studio_material_categories_table '
      'WHERE name = ? COLLATE NOCASE',
      [name],
    );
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
              ? 'SELECT * FROM studio_quotes_table ORDER BY updated_at DESC'
              : 'SELECT * FROM studio_quotes_table WHERE work_id = ? '
                    'ORDER BY updated_at DESC',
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

  // ------------------------------------------------------------- activity

  Future<List<StudioActivity>> allActivity() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_history_table ORDER BY created_at DESC',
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
