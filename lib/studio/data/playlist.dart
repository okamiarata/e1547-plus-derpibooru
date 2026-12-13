import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:flutter/foundation.dart';

/// Playlist (§189, Okami 2026-12-12): a general section in
/// every mode. Folders are playlists (they can nest); items
/// are songs/videos sent from Gallery sources, local audio/
/// video files, or imported links. Stored locally, raw SQL
/// like the rest of the studio tables (schema v43).
enum PlaylistMediaKind { audio, video }

enum PlaylistSourceKind { gallery, file, link }

@immutable
class PlaylistFolder {
  const PlaylistFolder({
    this.id,
    required this.name,
    this.parentId,
    this.itemCount = 0,
    this.folderCount = 0,
  });

  factory PlaylistFolder.fromRow(Map<String, Object?> row) => PlaylistFolder(
    id: row['id'] as int?,
    name: row['name'] as String? ?? '',
    parentId: row['parent_id'] as int?,
    itemCount: (row['item_count'] as num?)?.toInt() ?? 0,
    folderCount: (row['folder_count'] as num?)?.toInt() ?? 0,
  );

  final int? id;
  final String name;
  final int? parentId;
  final int itemCount;
  final int folderCount;
}

@immutable
class PlaylistItem {
  const PlaylistItem({
    this.id,
    this.folderId,
    required this.title,
    required this.mediaKind,
    required this.sourceKind,
    this.artist = '',
    this.sourceHost = '',
    this.sourcePostId,
    this.url = '',
    this.filePath = '',
    this.thumbnailUrl = '',
    this.nsfw = false,
  });

  factory PlaylistItem.fromRow(Map<String, Object?> row) => PlaylistItem(
    id: row['id'] as int?,
    folderId: row['folder_id'] as int?,
    title: row['title'] as String? ?? '',
    mediaKind: row['media_kind'] == 'video'
        ? PlaylistMediaKind.video
        : PlaylistMediaKind.audio,
    sourceKind: switch (row['source_kind']) {
      'file' => PlaylistSourceKind.file,
      'link' => PlaylistSourceKind.link,
      _ => PlaylistSourceKind.gallery,
    },
    artist: row['artist'] as String? ?? '',
    sourceHost: row['source_host'] as String? ?? '',
    sourcePostId: row['source_post_id'] as int?,
    url: row['url'] as String? ?? '',
    filePath: row['file_path'] as String? ?? '',
    thumbnailUrl: row['thumbnail_url'] as String? ?? '',
    nsfw: (row['nsfw'] as int? ?? 0) != 0,
  );

  final int? id;
  final int? folderId;
  final String title;
  final PlaylistMediaKind mediaKind;
  final PlaylistSourceKind sourceKind;
  final String artist;
  final String sourceHost;
  final int? sourcePostId;

  /// Page/direct-media URL for gallery and link items.
  final String url;

  /// Local path for file items; direct media URL otherwise
  /// when the source exposed one (gallery file).
  final String filePath;
  final String thumbnailUrl;
  final bool nsfw;

  bool get isVideo => mediaKind == PlaylistMediaKind.video;

  /// What the shared media viewer should play, if anything
  /// direct is known. Link items without a direct file fall
  /// back to their page URL (embed/browser handling there).
  String get playableUrl => filePath.isNotEmpty ? filePath : url;

  PlaylistItem copyWith({int? folderId, bool clearFolder = false}) =>
      PlaylistItem(
        id: id,
        folderId: clearFolder ? null : folderId ?? this.folderId,
        title: title,
        mediaKind: mediaKind,
        sourceKind: sourceKind,
        artist: artist,
        sourceHost: sourceHost,
        sourcePostId: sourcePostId,
        url: url,
        filePath: filePath,
        thumbnailUrl: thumbnailUrl,
        nsfw: nsfw,
      );
}

/// Media kind from a file name / URL extension, or null when
/// it is neither audio nor video we can file in Playlist.
PlaylistMediaKind? playlistMediaKindFor(String nameOrUrl) {
  final String path = (Uri.tryParse(nameOrUrl.trim())?.path ?? nameOrUrl)
      .toLowerCase();
  const Set<String> audio = {
    '.mp3',
    '.ogg',
    '.oga',
    '.opus',
    '.wav',
    '.flac',
    '.m4a',
    '.aac',
  };
  const Set<String> video = {
    '.mp4',
    '.webm',
    '.mov',
    '.m4v',
    '.mkv',
    '.avi',
    '.m3u8',
  };
  if (audio.any(path.endsWith)) return PlaylistMediaKind.audio;
  if (video.any(path.endsWith)) return PlaylistMediaKind.video;
  return null;
}

class PlaylistRepository {
  PlaylistRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  Future<List<PlaylistFolder>> folders({int? parentId}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT f.*, '
          '(SELECT COUNT(*) FROM studio_playlist_items_table i '
          ' WHERE i.folder_id = f.id) AS item_count, '
          '(SELECT COUNT(*) FROM studio_playlists_table c '
          ' WHERE c.parent_id = f.id) AS folder_count '
          'FROM studio_playlists_table f '
          'WHERE f.parent_id IS ? ORDER BY f.name COLLATE NOCASE ASC',
          variables: [Variable<int>(parentId)],
        )
        .get();
    return rows.map((row) => PlaylistFolder.fromRow(row.data)).toList();
  }

  Future<List<PlaylistFolder>> allFolders() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_playlists_table '
          'ORDER BY name COLLATE NOCASE ASC',
        )
        .get();
    return rows.map((row) => PlaylistFolder.fromRow(row.data)).toList();
  }

  Future<PlaylistFolder?> folder(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_playlists_table WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    return rows.isEmpty ? null : PlaylistFolder.fromRow(rows.single.data);
  }

  Future<int> createFolder(String name, {int? parentId}) async {
    final String now = DateTime.now().toIso8601String();
    await database.customStatement(
      'INSERT INTO studio_playlists_table '
      '(name, parent_id, created_at, updated_at) VALUES (?, ?, ?, ?)',
      [name.trim(), parentId, now, now],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  Future<void> renameFolder(int id, String name) async {
    await database.customStatement(
      'UPDATE studio_playlists_table SET name = ?, updated_at = ? '
      'WHERE id = ?',
      [name.trim(), DateTime.now().toIso8601String(), id],
    );
    version.value++;
  }

  /// Deletes the folder, its subfolders and their items.
  /// Local files are never deleted: file items only point at
  /// the user's own file.
  Future<void> deleteFolder(int id) async {
    final List<int> ids = [id];
    for (int i = 0; i < ids.length; i++) {
      final List<QueryRow> rows = await database
          .customSelect(
            'SELECT id FROM studio_playlists_table WHERE parent_id = ?',
            variables: [Variable.withInt(ids[i])],
          )
          .get();
      ids.addAll(rows.map((row) => row.read<int>('id')));
    }
    final String marks = List.filled(ids.length, '?').join(', ');
    await database.customStatement(
      'DELETE FROM studio_playlist_items_table '
      'WHERE folder_id IN ($marks)',
      ids,
    );
    await database.customStatement(
      'DELETE FROM studio_playlists_table WHERE id IN ($marks)',
      ids,
    );
    version.value++;
  }

  Future<List<PlaylistItem>> items({int? folderId}) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_playlist_items_table '
          'WHERE folder_id IS ? ORDER BY created_at ASC, id ASC',
          variables: [Variable<int>(folderId)],
        )
        .get();
    return rows.map((row) => PlaylistItem.fromRow(row.data)).toList();
  }

  /// Adds [item]; a gallery post already filed in the same
  /// folder is not duplicated (returns its existing id).
  Future<int> addItem(PlaylistItem item) async {
    if (item.sourceKind == PlaylistSourceKind.gallery &&
        item.sourcePostId != null) {
      final List<QueryRow> rows = await database
          .customSelect(
            'SELECT id FROM studio_playlist_items_table '
            'WHERE folder_id IS ? AND source_host = ? '
            'AND source_post_id = ?',
            variables: [
              Variable<int>(item.folderId),
              Variable.withString(item.sourceHost),
              Variable.withInt(item.sourcePostId!),
            ],
          )
          .get();
      if (rows.isNotEmpty) return rows.single.read<int>('id');
    }
    final String now = DateTime.now().toIso8601String();
    await database.customStatement(
      'INSERT INTO studio_playlist_items_table (folder_id, title, '
      'media_kind, source_kind, artist, source_host, source_post_id, '
      'url, file_path, thumbnail_url, nsfw, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        item.folderId,
        item.title,
        item.mediaKind.name,
        item.sourceKind.name,
        item.artist,
        item.sourceHost,
        item.sourcePostId,
        item.url,
        item.filePath,
        item.thumbnailUrl,
        if (item.nsfw) 1 else 0,
        now,
        now,
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  Future<void> moveItem(int itemId, int? folderId) async {
    await database.customStatement(
      'UPDATE studio_playlist_items_table SET folder_id = ?, '
      'updated_at = ? WHERE id = ?',
      [folderId, DateTime.now().toIso8601String(), itemId],
    );
    version.value++;
  }

  Future<void> deleteItem(int id) async {
    await database.customStatement(
      'DELETE FROM studio_playlist_items_table WHERE id = ?',
      [id],
    );
    version.value++;
  }
}
