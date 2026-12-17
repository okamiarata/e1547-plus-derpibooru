import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§655 fresh database opens at current schema', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    final List<QueryRow> rows = await db
        .customSelect('PRAGMA table_info(studio_references_table)')
        .get();
    expect(
      rows.map((r) => r.read<String>('name')),
      containsAll(['category_type', 'category_value']),
    );
    await db.close();
  });

  test('§655 old user_version with later columns reopens, data kept', () async {
    final Directory dir = await Directory.systemTemp.createTemp('fh655');
    final File file = File('${dir.path}/app.sqlite');
    try {
      AppDatabase db = AppDatabase(NativeDatabase(file));
      await db.customStatement(
        "INSERT INTO studio_references_table "
        "(title, kind, path, created_at, category_type, category_value) "
        "VALUES ('ref', 'image', '/tmp/x.png', '2026-12-17', "
        "'species', 'wolf')",
      );
      await db.customStatement(
        "INSERT INTO studio_manual_published_table "
        "(host, kind, title, url, created_at) VALUES "
        "('https://derpibooru.org', 'commission', 'kept', "
        "'https://derpibooru.org/images/1', '2026-12-17')",
      );
      // Simulate the desktop AppImage failure: columns from a
      // partially applied migration exist, user_version is old,
      // so onUpgrade replays the ALTERs (duplicate category_type).
      await db.customStatement('PRAGMA user_version = 11');
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      final List<QueryRow> refs = await db
          .customSelect(
            'SELECT category_type, category_value '
            'FROM studio_references_table',
          )
          .get();
      expect(refs.single.read<String>('category_type'), 'species');
      expect(refs.single.read<String>('category_value'), 'wolf');
      final List<QueryRow> manual = await db
          .customSelect('SELECT title FROM studio_manual_published_table')
          .get();
      expect(manual.single.read<String>('title'), 'kept');
      final List<QueryRow> version = await db
          .customSelect('PRAGMA user_version')
          .get();
      expect(version.single.read<int>('user_version'), db.schemaVersion);
      await db.close();
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('§655 restore swap keeps previous local DB as backup', () async {
    final Directory dir = await Directory.systemTemp.createTemp('fh655swap');
    try {
      final String dbPath = '${dir.path}/app.db';
      await File(dbPath).writeAsString('old-local');
      await File('$dbPath.new').writeAsString('restored');
      expect(await completeDbImport(dbPath: dbPath), isTrue);
      expect(await File(dbPath).readAsString(), 'restored');
      expect(await File('$dbPath.pre-restore.bak').readAsString(), 'old-local');
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
