import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/useful_page.dart';
import 'package:flutter/foundation.dart';

/// Stores the subscribed feeds in the app's Drift database
/// (table `feeds`, created by raw SQL in
/// `lib/app/data/storage.dart` — no generated table code, same
/// pattern as `CharacterRepository`).
///
/// [version] is static on purpose: every repository instance —
/// every page — shares it, so a write from the manage page
/// refreshes every feeds page behind it.
class FeedRepository {
  FeedRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  Future<List<FeedSubscription>> all() async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT * FROM feeds ORDER BY created_at ASC, id ASC')
        .get();
    return rows.map((row) => FeedSubscription.fromRow(row.data)).toList();
  }

  /// Inserts [feed] and returns its new id. The URL is unique:
  /// inserting the same URL twice throws (the add-feed form
  /// checks first and shows "already subscribed" instead).
  Future<int> insert(FeedSubscription feed) async {
    final DateTime now = DateTime.now();
    final FeedSubscription stored = feed.copyWith(createdAt: now);
    await database.customStatement(
      'INSERT INTO feeds (url, title, category, created_at) '
      'VALUES (?, ?, ?, ?)',
      [
        stored.url,
        stored.title,
        stored.category.name,
        stored.createdAt.toIso8601String(),
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  Future<void> update(FeedSubscription feed) async {
    final int? id = feed.id;
    if (id == null) {
      throw ArgumentError('Cannot update a feed without an id.');
    }
    await database.customStatement(
      'UPDATE feeds SET url = ?, title = ?, category = ? WHERE id = ?',
      [feed.url, feed.title, feed.category.name, id],
    );
    version.value++;
  }

  Future<void> delete(int id) async {
    await database.customStatement('DELETE FROM feeds WHERE id = ?', [id]);
    version.value++;
  }

  Future<bool> hasUrl(String url) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT id FROM feeds WHERE url = ?',
          variables: [Variable.withString(url)],
        )
        .get();
    return rows.isNotEmpty;
  }
}

/// Stores the Useful Pages list in the app's Drift database
/// (table `useful_pages`, schema v18 — same raw-SQL pattern as
/// `FeedRepository`). The list starts empty: no seed entries.
class UsefulPagesRepository {
  UsefulPagesRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  Future<List<UsefulPage>> all() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM useful_pages ORDER BY created_at ASC, id ASC',
        )
        .get();
    return rows.map((row) => UsefulPage.fromRow(row.data)).toList();
  }

  /// Inserts [page] and returns its new id.
  Future<int> insert(UsefulPage page) async {
    final DateTime now = DateTime.now();
    final UsefulPage stored = page.copyWith(createdAt: now);
    await database.customStatement(
      'INSERT INTO useful_pages (title, url, category, description, '
      'created_at) VALUES (?, ?, ?, ?, ?)',
      [
        stored.title,
        stored.url,
        stored.category.name,
        stored.description,
        stored.createdAt.toIso8601String(),
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  Future<void> update(UsefulPage page) async {
    final int? id = page.id;
    if (id == null) {
      throw ArgumentError('Cannot update a useful page without an id.');
    }
    await database.customStatement(
      'UPDATE useful_pages SET title = ?, url = ?, category = ?, '
      'description = ? WHERE id = ?',
      [page.title, page.url, page.category.name, page.description, id],
    );
    version.value++;
  }

  Future<void> delete(int id) async {
    await database.customStatement('DELETE FROM useful_pages WHERE id = ?', [
      id,
    ]);
    version.value++;
  }
}
