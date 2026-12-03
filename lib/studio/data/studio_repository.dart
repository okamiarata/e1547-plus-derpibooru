import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/activity.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/published.dart';
import 'package:e1547/studio/data/reference.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:e1547/studio/data/work.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores the creator sections in the app's Drift database — works
/// (requests/projects), references, notes, published-post marks,
/// to-do tasks and the activity log (raw SQL in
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
    'description',
    'tags',
    'urgency',
    'technique',
    'due_date',
    'status',
    'created_at',
    'updated_at',
  ];

  List<Object?> _workValues(StudioWork work) => [
    work.title,
    work.kind.name,
    work.requester,
    work.description,
    jsonEncode(work.tags),
    work.urgency.name,
    work.technique,
    work.dueDate?.toIso8601String(),
    work.status.name,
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
  Future<void> setWorkStatus(StudioWork work, StudioWorkStatus status) async {
    final int? id = work.id;
    if (id == null) {
      throw ArgumentError('Cannot update a work without an id.');
    }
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
    'path',
    'note',
    'work_id',
    'created_at',
  ];

  List<Object?> _referenceValues(StudioReference reference) => [
    reference.title,
    reference.kind.name,
    reference.path,
    reference.note,
    reference.workId,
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
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_published_table WHERE host = ?',
          variables: [Variable.withString(host)],
        )
        .get();
    final Map<int, PublishedWorkKind> marks = {};
    for (final QueryRow row in rows) {
      final PublishedWorkMark mark = PublishedWorkMark.fromRow(row.data);
      marks[mark.postId] = mark.kind;
    }
    return marks;
  }

  /// Marks (or re-marks) a post.
  Future<void> setMark(String host, int postId, PublishedWorkKind kind) async {
    await database.customStatement(
      'INSERT OR REPLACE INTO studio_published_table '
      '(host, post_id, kind, marked_at) VALUES (?, ?, ?, ?)',
      [host, postId, kind.name, DateTime.now().toIso8601String()],
    );
    await _log(
      action: 'marked',
      section: 'published',
      target: '#$postId on $host',
      detail: kind.label,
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
