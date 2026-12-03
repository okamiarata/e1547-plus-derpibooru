import 'package:drift/drift.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/identity/data/database.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/task/task.dart';
import 'package:e1547/traits/traits.dart';
import 'package:notified_preferences/notified_preferences.dart';

// ignore: always_use_package_imports
import 'storage.drift.dart';

/// The user's own characters (OCs, fursonas, ponysonas) — the
/// character gallery (round 17) stores them in the same app
/// database as follows and tasks. Raw SQL on purpose: the table is
/// not a generated Drift table (no codegen for it — the generated
/// files are hand-maintained), so it is created with a plain
/// `CREATE TABLE` in `onCreate`/`onUpgrade` and read through
/// `CharacterRepository` with `customSelect`/`customStatement`.
/// Lists (images, tags) are JSON columns.
const String charactersTableSql = '''
CREATE TABLE IF NOT EXISTS characters_table (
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
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
''';

/// The creator sections' tables (round 18) — works (requests and
/// projects), references, notes, published-post marks, to-do tasks
/// and the activity log. Same pattern as `charactersTableSql`:
/// raw SQL on purpose, no generated Drift table code.
const String studioTablesSql = '''
CREATE TABLE IF NOT EXISTS studio_works_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  kind TEXT NOT NULL,
  requester TEXT,
  description TEXT,
  tags TEXT NOT NULL DEFAULT '[]',
  urgency TEXT NOT NULL,
  technique TEXT,
  due_date TEXT,
  status TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_references_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  kind TEXT NOT NULL,
  path TEXT NOT NULL,
  note TEXT,
  work_id INTEGER,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_notes_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  body TEXT,
  work_id INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_published_table (
  host TEXT NOT NULL,
  post_id INTEGER NOT NULL,
  kind TEXT NOT NULL,
  marked_at TEXT NOT NULL,
  PRIMARY KEY (host, post_id)
);
CREATE TABLE IF NOT EXISTS studio_tasks_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  notes TEXT,
  due_date TEXT,
  reminder_at TEXT,
  done INTEGER NOT NULL DEFAULT 0,
  work_id INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_history_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  action TEXT NOT NULL,
  section TEXT NOT NULL,
  target TEXT NOT NULL,
  detail TEXT,
  created_at TEXT NOT NULL
);
''';

@DriftDatabase(
  tables: [
    IdentitiesTable,
    TraitsTable,
    HistoriesTable,
    HistoriesIdentitiesTable,
    FollowsTable,
    FollowsIdentitiesTable,
    TasksTable,
    TasksIdentitiesTable,
    QueryStorageTable,
    FileCacheTable,
  ],
)
class AppDatabase extends $AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 11;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) {
      return m.createAll().then((_) async {
        await customStatement(charactersTableSql);
        await customStatement(studioTablesSql);
        await customStatement('''
              CREATE TRIGGER delete_identity_follows
              AFTER DELETE ON identities_table
              BEGIN
                  DELETE FROM follows_table
                  WHERE id IN (SELECT follow FROM follows_identities_table WHERE identity = OLD.id);
              END;
              CREATE TRIGGER delete_identity_histories
              AFTER DELETE ON identities_table
              BEGIN
                  DELETE FROM histories_table
                  WHERE id IN (SELECT history FROM histories_identities_table WHERE identity = OLD.id);
              END;
              CREATE TRIGGER delete_identity_tasks
              AFTER DELETE ON identities_table
              BEGIN
                  DELETE FROM tasks_table
                  WHERE id IN (SELECT task FROM tasks_identities_table WHERE identity = OLD.id);
              END;
            ''');
      });
    },
    onUpgrade: (m, from, to) async {
      if (from < 4) {
        await customStatement('''
              DELETE FROM identities_table
              WHERE type != 'e621';
              ''');
        await m.alterTable(TableMigration(identitiesTable));
        await m.alterTable(
          TableMigration(
            traitsTable,
            newColumns: [traitsTable.userId, traitsTable.perPage],
          ),
        );
      }
      if (from < 5) {
        await m.alterTable(
          TableMigration(
            traitsTable,
            newColumns: [traitsTable.writeHistory, traitsTable.trimHistory],
          ),
        );
      }
      if (from < 6) {
        final existing = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'tasks_table'",
        ).get();
        if (existing.isEmpty) {
          await m.createTable(tasksTable);
          await m.createTable(tasksIdentitiesTable);
          await customStatement('''
                CREATE TRIGGER delete_identity_tasks
                AFTER DELETE ON identities_table
                BEGIN
                    DELETE FROM tasks_table
                    WHERE id IN (SELECT task FROM tasks_identities_table WHERE identity = OLD.id);
                END;
              ''');
        }
      }
      if (from >= 6 && from < 7) {
        await m.addColumn(tasksTable, tasksTable.metadata);
      }
      if (from < 8) {
        await m.createTable(queryStorageTable);
      }
      if (from < 9) {
        await m.createTable(fileCacheTable);
        // createTable does not create indexes, unlike createAll.
        await m.create(fileCacheLookup);
        await m.create(fileCacheTouched);
      }
      if (from < 10) {
        await customStatement(charactersTableSql);
      }
      if (from < 11) {
        await customStatement(studioTablesSql);
      }
    },
    beforeOpen: (details) => customStatement('PRAGMA foreign_keys = ON'),
  );
}

/// Holds various databases for the app.
class AppStorage {
  const AppStorage({
    required this.preferences,
    required this.temporaryFiles,
    required this.queryCache,
    required this.sqlite,
  });

  final SharedPreferences preferences;
  final String temporaryFiles;
  final CachedQuery queryCache;
  final AppDatabase sqlite;

  Future<void> close() async {
    queryCache.deleteCache();
    await sqlite.close();
  }
}
