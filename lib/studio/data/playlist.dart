import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter/foundation.dart';

/// Playlist (§189, Okami 2026-12-12): a general section in
/// every mode. Folders are playlists (they can nest); items
/// are songs/videos sent from Gallery sources, local audio/
/// video files, or imported links. Stored locally, raw SQL
/// like the rest of the studio tables (schema v43).
enum PlaylistMediaKind { audio, video }

enum PlaylistSourceKind { gallery, file, link, radio, podcast, streaming }

@immutable
class PlaylistFolder {
  const PlaylistFolder({
    this.id,
    required this.name,
    this.parentId,
    this.itemCount = 0,
    this.folderCount = 0,
    this.kind = 'mixed',
  });

  factory PlaylistFolder.fromRow(Map<String, Object?> row) => PlaylistFolder(
    id: row['id'] as int?,
    name: row['name'] as String? ?? '',
    parentId: row['parent_id'] as int?,
    itemCount: (row['item_count'] as num?)?.toInt() ?? 0,
    folderCount: (row['folder_count'] as num?)?.toInt() ?? 0,
    kind: row['kind'] as String? ?? 'mixed',
  );

  final int? id;
  final String name;
  final int? parentId;
  final int itemCount;
  final int folderCount;

  /// §252/§368/§429: 'audio', 'video', 'radio',
  /// 'podcast', 'streaming' or legacy 'mixed' (every
  /// section).
  final String kind;

  bool get isAudio => kind == 'audio' || kind == 'mixed';
  bool get isVideo => kind == 'video' || kind == 'mixed';
  bool get isRadio => kind == 'radio' || kind == 'mixed';
  bool get isPodcast => kind == 'podcast' || kind == 'mixed';
  bool get isStreaming => kind == 'streaming' || kind == 'mixed';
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
    this.liked = false,
    this.tags = const [],
    this.coverPath = '',
    this.watchLater = false,
    this.lastPlayedAt,
    this.createdAt,
    this.description = '',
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
      'radio' => PlaylistSourceKind.radio,
      'podcast' => PlaylistSourceKind.podcast,
      'streaming' => PlaylistSourceKind.streaming,
      _ => PlaylistSourceKind.gallery,
    },
    artist: row['artist'] as String? ?? '',
    sourceHost: row['source_host'] as String? ?? '',
    sourcePostId: row['source_post_id'] as int?,
    url: row['url'] as String? ?? '',
    filePath: row['file_path'] as String? ?? '',
    thumbnailUrl: row['thumbnail_url'] as String? ?? '',
    nsfw: (row['nsfw'] as int? ?? 0) != 0,
    liked: (row['liked'] as int? ?? 0) != 0,
    tags: _tagsFromRow(row['tags']),
    coverPath: row['cover_path'] as String? ?? '',
    watchLater: (row['watch_later'] as int? ?? 0) != 0,
    lastPlayedAt: DateTime.tryParse(row['last_played_at'] as String? ?? ''),
    createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
  );

  static List<String> _tagsFromRow(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((tag) => tag.toString()).toList();
      }
    } on FormatException {
      // Fall through to comma split.
    }
    return raw
        .split(',')
        .map((tag) => tag.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }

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

  /// §249: like = favorite.
  final bool liked;
  final List<String> tags;

  /// Manual cover image file (§249); wins over [thumbnailUrl].
  final String coverPath;

  /// §369: Watch Later mark, like Feeds.
  final bool watchLater;

  /// §369: last playback, for Multimedia History.
  final DateTime? lastPlayedAt;
  final DateTime? createdAt;

  /// §1071: source synopsis/info for the detail
  /// (HentaiDB series). Transient: saved rows keep
  /// title/artist/tags, reopening from the source
  /// refetches it.
  final String description;

  bool get isVideo => mediaKind == PlaylistMediaKind.video;
  bool get isRadio => sourceKind == PlaylistSourceKind.radio;
  bool get isPodcast => sourceKind == PlaylistSourceKind.podcast;
  bool get isStreaming => sourceKind == PlaylistSourceKind.streaming;

  /// §701: actually live, as opposed to merely filed
  /// under Streaming. A Nextcloud/WebDAV mp4 opened from
  /// Streaming (Okami 2026-12-18) is a finite file: the
  /// bar showed LIVE, disabled seek and treated it as a
  /// stream fragment. Radio is always live; a Streaming
  /// entry is live only with its `live` tag (Picarto/
  /// Twitch/Kick/YouTube live) or a stream URL with no
  /// finite media file behind it (HLS, extensionless) —
  /// never when the playable URL is a media file.
  bool get isLive {
    if (isRadio) return true;
    if (tags.contains('live')) return true;
    if (!isStreaming) return false;
    // §784 (Okami 2026-12-20 01:08 CST): an AniPM
    // episode page carried streaming/live/video tags.
    // Episode pages and VOD pages are finite, however
    // extensionless their URL; only the explicit live
    // tag / HLS / stream shape below is live.
    if (isEpisodePageUrl(playableUrl)) return false;
    final Uri? uri = Uri.tryParse(playableUrl.trim());
    final String host = (uri?.host ?? '').toLowerCase();
    if (host.endsWith('youtube.com') ||
        host.endsWith('tiktok.com') ||
        host.endsWith('bilibili.com')) {
      return false;
    }
    final String path =
        Uri.tryParse(playableUrl.trim())?.path.toLowerCase() ?? '';
    const Set<String> finite = {
      '.mp4',
      '.webm',
      '.mov',
      '.m4v',
      '.mkv',
      '.avi',
      '.mp3',
      '.ogg',
      '.oga',
      '.opus',
      '.wav',
      '.flac',
      '.m4a',
      '.aac',
    };
    return !finite.any(path.endsWith);
  }

  /// What the shared media viewer should play, if anything
  /// direct is known. Link items without a direct file fall
  /// back to their page URL (embed/browser handling there).
  String get playableUrl => filePath.isNotEmpty ? filePath : url;

  /// §495: the body for Share/Export. The model carries no
  /// description, so the document states what it does know
  /// — kind, source and origin — instead of exporting a
  /// bare title; the tags travel as document tags and the
  /// local file path never travels as text (the file itself
  /// is offered as-is by the chooser).
  String get exportBody => [
    '- Type: ${mediaKind == PlaylistMediaKind.video ? 'Video' : 'Audio'}',
    '- Source: ${switch (sourceKind) {
      PlaylistSourceKind.gallery => 'Gallery',
      PlaylistSourceKind.file => 'Local file',
      PlaylistSourceKind.link => 'Link',
      PlaylistSourceKind.radio => 'Radio',
      PlaylistSourceKind.podcast => 'Podcast',
      PlaylistSourceKind.streaming => 'Streaming',
    }}',
    if (artist.trim().isNotEmpty) '- Artist: ${artist.trim()}',
    if (sourceHost.trim().isNotEmpty) '- Host: ${sourceHost.trim()}',
    if (sourcePostId != null) '- Source post: #$sourcePostId',
    if (createdAt != null)
      '- Added: ${createdAt!.toIso8601String().split('T').first}',
  ].join('\n');

  PlaylistItem copyWith({
    int? folderId,
    bool clearFolder = false,
    String? title,
    String? artist,
    String? sourceHost,
    String? url,
    String? filePath,
    String? thumbnailUrl,
    bool? nsfw,
    bool? liked,
    List<String>? tags,
    String? coverPath,
    bool? watchLater,
    DateTime? lastPlayedAt,
    String? description,
  }) => PlaylistItem(
    id: id,
    folderId: clearFolder ? null : folderId ?? this.folderId,
    title: title ?? this.title,
    mediaKind: mediaKind,
    sourceKind: sourceKind,
    artist: artist ?? this.artist,
    sourceHost: sourceHost ?? this.sourceHost,
    sourcePostId: sourcePostId,
    url: url ?? this.url,
    filePath: filePath ?? this.filePath,
    thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    nsfw: nsfw ?? this.nsfw,
    liked: liked ?? this.liked,
    tags: tags ?? this.tags,
    coverPath: coverPath ?? this.coverPath,
    watchLater: watchLater ?? this.watchLater,
    lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
    createdAt: createdAt,
    description: description ?? this.description,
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
    '.m4b',
    '.aac',
    '.aif',
    '.aiff',
    '.wma',
    '.amr',
    '.mka',
    '.mid',
    '.midi',
    '.ac3',
    '.dts',
    '.3ga',
    '.weba',
    '.caf',
    '.ape',
    '.wv',
    '.tta',
    '.dsf',
    '.dff',
    '.spx',
  };
  const Set<String> video = {
    '.mp4',
    '.webm',
    '.mov',
    '.m4v',
    '.mkv',
    '.avi',
    '.m3u8',
    '.mpg',
    '.mpeg',
    '.wmv',
    '.flv',
    '.ogv',
    '.3gp',
    '.3g2',
    '.ts',
    '.mts',
    '.m2ts',
    '.vob',
    '.f4v',
    '.asf',
    '.rm',
    '.rmvb',
    '.divx',
    '.3gpp',
    '.m2v',
    '.mxf',
  };
  if (audio.any(path.endsWith)) return PlaylistMediaKind.audio;
  if (video.any(path.endsWith)) return PlaylistMediaKind.video;
  return null;
}

/// §607: media kind from the file's magic bytes, for files
/// whose name has no (or a wrong) extension — a FLAC song
/// must import however it is named. Returns null when the
/// header is not a known audio/video container.
Future<PlaylistMediaKind?> playlistMediaKindForFile(String path) async {
  final PlaylistMediaKind? byName = playlistMediaKindFor(path);
  if (byName != null) return byName;
  try {
    final File file = File(path);
    if (!file.existsSync()) return null;
    final RandomAccessFile raf = await file.open();
    try {
      final List<int> head = await raf.read(16);
      return playlistMediaKindForMagic(head);
    } finally {
      await raf.close();
    }
  } on Object {
    return null;
  }
}

/// Magic-byte sniffing seam (testable): FLAC `fLaC`, Ogg
/// `OggS` (Vorbis/Opus), ID3 / MP3 frame sync, WAV `RIFF`,
/// AAC ADTS sync, MP4/MOV `ftyp`, WebM/Matroska EBML,
/// AVI `RIFF....AVI `, FLV, ASF/WMV GUID.
PlaylistMediaKind? playlistMediaKindForMagic(List<int> b) {
  bool starts(String ascii, [int offset = 0]) {
    if (b.length < offset + ascii.length) return false;
    for (int i = 0; i < ascii.length; i++) {
      if (b[offset + i] != ascii.codeUnitAt(i)) return false;
    }
    return true;
  }

  if (starts('fLaC') || starts('OggS') || starts('ID3')) {
    return PlaylistMediaKind.audio;
  }
  if (b.length >= 2 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) {
    return PlaylistMediaKind.audio; // MP3 / AAC ADTS sync
  }
  if (starts('RIFF')) {
    return starts('AVI ', 8)
        ? PlaylistMediaKind.video
        : PlaylistMediaKind.audio;
  }
  if (starts('ftyp', 4) || starts('FLV')) return PlaylistMediaKind.video;
  if (b.length >= 4 &&
      b[0] == 0x1A &&
      b[1] == 0x45 &&
      b[2] == 0xDF &&
      b[3] == 0xA3) {
    return PlaylistMediaKind.video; // WebM / Matroska
  }
  if (b.length >= 4 &&
      b[0] == 0x30 &&
      b[1] == 0x26 &&
      b[2] == 0xB2 &&
      b[3] == 0x75) {
    return PlaylistMediaKind.video; // ASF / WMV
  }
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

  Future<int> createFolder(
    String name, {
    int? parentId,
    String kind = 'mixed',
  }) async {
    final String now = DateTime.now().toIso8601String();
    await database.customStatement(
      'INSERT INTO studio_playlists_table '
      '(name, parent_id, kind, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [name.trim(), parentId, kind, now, now],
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
      'url, file_path, thumbnail_url, nsfw, liked, tags, '
      'cover_path, watch_later, last_played_at, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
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
        if (item.liked) 1 else 0,
        jsonEncode(item.tags),
        item.coverPath,
        if (item.watchLater) 1 else 0,
        item.lastPlayedAt?.toIso8601String() ?? '',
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

  /// §249: every item (search / favorites across folders).
  Future<List<PlaylistItem>> allItems() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_playlist_items_table '
          'ORDER BY created_at ASC, id ASC',
        )
        .get();
    return rows.map((row) => PlaylistItem.fromRow(row.data)).toList();
  }

  /// §249: items of a folder and its subfolders (Play All).
  Future<List<PlaylistItem>> itemsRecursive(int? folderId) async {
    final List<PlaylistItem> all = await allItems();
    if (folderId == null) return all;
    final List<PlaylistFolder> folders = await allFolders();
    final Set<int> ids = {folderId};
    for (int i = 0; i < ids.length; i++) {
      for (final PlaylistFolder folder in folders) {
        if (folder.parentId != null &&
            ids.contains(folder.parentId) &&
            folder.id != null) {
          ids.add(folder.id!);
        }
      }
    }
    return all.where((item) => ids.contains(item.folderId)).toList();
  }

  /// §249: edit metadata (title/artist/tags/cover/NSFW/like).
  Future<void> updateItem(PlaylistItem item) async {
    if (item.id == null) return;
    await database.customStatement(
      'UPDATE studio_playlist_items_table SET title = ?, '
      'artist = ?, thumbnail_url = ?, nsfw = ?, liked = ?, '
      'tags = ?, cover_path = ?, watch_later = ?, url = ?, updated_at = ? WHERE id = ?',
      [
        item.title,
        item.artist,
        item.thumbnailUrl,
        if (item.nsfw) 1 else 0,
        if (item.liked) 1 else 0,
        jsonEncode(item.tags),
        item.coverPath,
        if (item.watchLater) 1 else 0,
        item.url,
        DateTime.now().toIso8601String(),
        item.id,
      ],
    );
    version.value++;
  }

  Future<void> setLiked(int itemId, bool liked) async {
    await database.customStatement(
      'UPDATE studio_playlist_items_table SET liked = ?, '
      'updated_at = ? WHERE id = ?',
      [if (liked) 1 else 0, DateTime.now().toIso8601String(), itemId],
    );
    version.value++;
  }

  /// §369: Watch Later toggle from a tile menu.
  Future<void> setWatchLater(int itemId, bool watchLater) async {
    await database.customStatement(
      'UPDATE studio_playlist_items_table SET watch_later = ?, '
      'updated_at = ? WHERE id = ?',
      [if (watchLater) 1 else 0, DateTime.now().toIso8601String(), itemId],
    );
    version.value++;
  }

  /// §369: playback History, newest first in the page.
  Future<void> markPlayed(int itemId) async {
    await database.customStatement(
      'UPDATE studio_playlist_items_table SET last_played_at = ? '
      'WHERE id = ?',
      [DateTime.now().toIso8601String(), itemId],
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

/// §249: Playlist ordering.
enum PlaylistSort { date, name }

List<PlaylistItem> sortPlaylistItems(
  List<PlaylistItem> items,
  PlaylistSort sort, {
  bool ascending = true,
}) {
  final List<PlaylistItem> sorted = [...items];
  sorted.sort((a, b) {
    final int result = switch (sort) {
      PlaylistSort.name => a.title.toLowerCase().compareTo(
        b.title.toLowerCase(),
      ),
      PlaylistSort.date => (a.createdAt ?? DateTime(0)).compareTo(
        b.createdAt ?? DateTime(0),
      ),
    };
    return ascending ? result : -result;
  });
  return sorted;
}

/// §249: search by name, artist, tag or folder name.
bool playlistItemMatches(
  PlaylistItem item,
  String query, {
  String folderName = '',
}) {
  final String q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return item.title.toLowerCase().contains(q) ||
      item.artist.toLowerCase().contains(q) ||
      folderName.toLowerCase().contains(q) ||
      item.tags.any((tag) => tag.toLowerCase().contains(q));
}
