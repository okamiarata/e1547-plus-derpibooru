import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/task5.dart';
import 'package:flutter/foundation.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saf_stream/saf_stream.dart';

/// §653 Wallpapers (general, every mode): folders of
/// images/GIF/video from posts, Downloads or manual files,
/// one active folder with optional rotation, current +
/// history, preview/apply, and honest platform limits.
///
/// Android can set home/lock stills and run FluffyHoofs'
/// own live wallpaper (GIF/video, muted, paused when not
/// visible). Muzei is an optional still-image provider.
/// Desktop sets a still desktop background; rotation only
/// advances while FluffyHoofs/background work can run.
/// iOS cannot set wallpapers from the app.
enum WallpaperMediaKind { image, gif, video }

enum WallpaperSourceKind { post, download, manual, url }

enum WallpaperOrder { sequential, shuffle }

enum WallpaperTarget { home, lock, both }

enum WallpaperFit { cover, contain }

WallpaperMediaKind? wallpaperKindForExt(String ext) =>
    switch (ext.toLowerCase().replaceFirst('.', '')) {
      'jpg' ||
      'jpeg' ||
      'png' ||
      'webp' ||
      'bmp' ||
      'avif' => WallpaperMediaKind.image,
      'gif' => WallpaperMediaKind.gif,
      'mp4' ||
      'webm' ||
      'mov' ||
      'm4v' ||
      'mkv' ||
      'avi' => WallpaperMediaKind.video,
      _ => null,
    };

String wallpaperExtOf(String value) {
  final String path = Uri.tryParse(value)?.path ?? value;
  final int dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return '';
  return path.substring(dot + 1).toLowerCase().split('?').first;
}

class WallpaperItem {
  const WallpaperItem({
    required this.id,
    required this.title,
    required this.kind,
    required this.sourceKind,
    this.mediaUrl = '',
    this.filePath = '',
    this.thumbnailUrl = '',
    this.postUrl = '',
    this.host = '',
    this.postId,
    this.artist = '',
    this.ext = '',
    this.nsfw = false,
    this.createdAt,
  });

  final String id;
  final String title;
  final WallpaperMediaKind kind;
  final WallpaperSourceKind sourceKind;
  final String mediaUrl;
  final String filePath;
  final String thumbnailUrl;
  final String postUrl;
  final String host;
  final int? postId;
  final String artist;
  final String ext;
  final bool nsfw;
  final DateTime? createdAt;

  String get previewSource => thumbnailUrl.isNotEmpty
      ? thumbnailUrl
      : filePath.isNotEmpty
      ? filePath
      : mediaUrl;

  bool get isAnimated => kind != WallpaperMediaKind.image;

  WallpaperItem copyWith({String? filePath, String? title}) => WallpaperItem(
    id: id,
    title: title ?? this.title,
    kind: kind,
    sourceKind: sourceKind,
    mediaUrl: mediaUrl,
    filePath: filePath ?? this.filePath,
    thumbnailUrl: thumbnailUrl,
    postUrl: postUrl,
    host: host,
    postId: postId,
    artist: artist,
    ext: ext,
    nsfw: nsfw,
    createdAt: createdAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'sourceKind': sourceKind.name,
    'mediaUrl': mediaUrl,
    'filePath': filePath,
    'thumbnailUrl': thumbnailUrl,
    'postUrl': postUrl,
    'host': host,
    'postId': postId,
    'artist': artist,
    'ext': ext,
    'nsfw': nsfw,
    'createdAt': createdAt?.toIso8601String(),
  };

  static WallpaperItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, Object?> json = raw.cast<String, Object?>();
    final String id = '${json['id'] ?? ''}';
    if (id.isEmpty) return null;
    return WallpaperItem(
      id: id,
      title: '${json['title'] ?? 'Wallpaper'}',
      kind: WallpaperMediaKind.values.firstWhere(
        (value) => value.name == json['kind'],
        orElse: () => WallpaperMediaKind.image,
      ),
      sourceKind: WallpaperSourceKind.values.firstWhere(
        (value) => value.name == json['sourceKind'],
        orElse: () => WallpaperSourceKind.manual,
      ),
      mediaUrl: '${json['mediaUrl'] ?? ''}',
      filePath: '${json['filePath'] ?? ''}',
      thumbnailUrl: '${json['thumbnailUrl'] ?? ''}',
      postUrl: '${json['postUrl'] ?? ''}',
      host: '${json['host'] ?? ''}',
      postId: (json['postId'] as num?)?.toInt(),
      artist: '${json['artist'] ?? ''}',
      ext: '${json['ext'] ?? ''}',
      nsfw: json['nsfw'] == true,
      createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
    );
  }
}

class WallpaperFolder {
  const WallpaperFolder({
    required this.id,
    required this.name,
    this.itemIds = const [],
    this.createdAt,
  });

  final String id;
  final String name;
  final List<String> itemIds;
  final DateTime? createdAt;

  WallpaperFolder copyWith({String? name, List<String>? itemIds}) =>
      WallpaperFolder(
        id: id,
        name: name ?? this.name,
        itemIds: itemIds ?? this.itemIds,
        createdAt: createdAt,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'itemIds': itemIds,
    'createdAt': createdAt?.toIso8601String(),
  };

  static WallpaperFolder? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, Object?> json = raw.cast<String, Object?>();
    final String id = '${json['id'] ?? ''}';
    if (id.isEmpty) return null;
    return WallpaperFolder(
      id: id,
      name: '${json['name'] ?? 'Folder'}',
      itemIds: [
        if (json['itemIds'] case final List<Object?> list)
          for (final Object? value in list) '$value',
      ],
      createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
    );
  }
}

class WallpaperHistoryEntry {
  const WallpaperHistoryEntry({
    required this.itemId,
    required this.appliedAt,
    required this.target,
    required this.live,
  });

  final String itemId;
  final DateTime appliedAt;
  final WallpaperTarget target;
  final bool live;

  Map<String, Object?> toJson() => {
    'itemId': itemId,
    'appliedAt': appliedAt.toIso8601String(),
    'target': target.name,
    'live': live,
  };

  static WallpaperHistoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, Object?> json = raw.cast<String, Object?>();
    final String itemId = '${json['itemId'] ?? ''}';
    if (itemId.isEmpty) return null;
    return WallpaperHistoryEntry(
      itemId: itemId,
      appliedAt:
          DateTime.tryParse('${json['appliedAt'] ?? ''}') ?? DateTime.now(),
      target: WallpaperTarget.values.firstWhere(
        (value) => value.name == json['target'],
        orElse: () => WallpaperTarget.both,
      ),
      live: json['live'] == true,
    );
  }
}

/// §666 rotation intervals: 30s, 1/2/5/10/15/30 min,
/// then the previous hourly options.
const List<int> wallpaperRotationIntervalSeconds = [
  30,
  60,
  120,
  300,
  600,
  900,
  1800,
  3600,
  10800,
  21600,
  43200,
  86400,
];

int clampWallpaperIntervalSeconds(int seconds) => seconds.clamp(30, 604800);

/// Migration: new seconds win; old minutes convert exactly.
int wallpaperIntervalSecondsFromJson(Map<String, Object?> json) {
  final num? seconds = json['intervalSeconds'] as num?;
  if (seconds != null) {
    return clampWallpaperIntervalSeconds(seconds.toInt());
  }
  final int minutes = (json['intervalMinutes'] as num?)?.toInt() ?? 60;
  return clampWallpaperIntervalSeconds(minutes * 60);
}

String wallpaperIntervalLabel(int seconds, {required bool spanish}) {
  if (seconds < 60) return spanish ? '$seconds s' : '$seconds sec';
  if (seconds < 3600) return '${seconds ~/ 60} min';
  return '${seconds ~/ 3600} h';
}

/// Android WorkManager periodic work cannot run below
/// 15 minutes; foreground/desktop timers use the exact
/// chosen interval.
Duration wallpaperBackgroundInterval(int seconds) => Duration(
  seconds: clampWallpaperIntervalSeconds(seconds).clamp(900, 604800),
);

bool wallpaperRotationDue(WallpapersState state, DateTime now) {
  final DateTime? last = state.lastAppliedAt;
  if (last == null) return true;
  return now.difference(last).inSeconds >= state.intervalSeconds - 1;
}

class WallpapersState {
  const WallpapersState({
    this.items = const [],
    this.folders = const [],
    this.history = const [],
    this.currentItemId,
    this.activeFolderId,
    this.autoplay = false,
    this.intervalSeconds = 3600,
    this.order = WallpaperOrder.sequential,
    this.target = WallpaperTarget.both,
    this.fit = WallpaperFit.cover,
    this.blur = 0,
    this.dim = 0,
    this.muzeiEnabled = false,
    this.shuffleSeed = 653,
    this.lastAppliedAt,
  });

  final List<WallpaperItem> items;
  final List<WallpaperFolder> folders;
  final List<WallpaperHistoryEntry> history;
  final String? currentItemId;
  final String? activeFolderId;
  final bool autoplay;
  final int intervalSeconds;

  /// §666 compatibility for older callers/tests. New code
  /// uses [intervalSeconds] so 30s/1/2/5/10 min are real.
  int get intervalMinutes => (intervalSeconds / 60).ceil();
  final WallpaperOrder order;
  final WallpaperTarget target;
  final WallpaperFit fit;
  final double blur;
  final double dim;
  final bool muzeiEnabled;
  final int shuffleSeed;
  final DateTime? lastAppliedAt;

  WallpaperItem? itemById(String? id) {
    for (final WallpaperItem item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  WallpaperFolder? folderById(String? id) {
    for (final WallpaperFolder folder in folders) {
      if (folder.id == id) return folder;
    }
    return null;
  }

  WallpaperItem? get current => itemById(currentItemId);
  WallpaperFolder? get activeFolder => folderById(activeFolderId);

  List<WallpaperItem> itemsIn(WallpaperFolder? folder) {
    if (folder == null) return items;
    return [
      for (final String id in folder.itemIds)
        if (itemById(id) case final WallpaperItem item) item,
    ];
  }

  WallpapersState copyWith({
    List<WallpaperItem>? items,
    List<WallpaperFolder>? folders,
    List<WallpaperHistoryEntry>? history,
    String? currentItemId,
    bool clearCurrent = false,
    String? activeFolderId,
    bool clearActiveFolder = false,
    bool? autoplay,
    int? intervalSeconds,
    WallpaperOrder? order,
    WallpaperTarget? target,
    WallpaperFit? fit,
    double? blur,
    double? dim,
    bool? muzeiEnabled,
    int? shuffleSeed,
    DateTime? lastAppliedAt,
  }) => WallpapersState(
    items: items ?? this.items,
    folders: folders ?? this.folders,
    history: history ?? this.history,
    currentItemId: clearCurrent ? null : currentItemId ?? this.currentItemId,
    activeFolderId: clearActiveFolder
        ? null
        : activeFolderId ?? this.activeFolderId,
    autoplay: autoplay ?? this.autoplay,
    intervalSeconds: intervalSeconds ?? this.intervalSeconds,
    order: order ?? this.order,
    target: target ?? this.target,
    fit: fit ?? this.fit,
    blur: blur ?? this.blur,
    dim: dim ?? this.dim,
    muzeiEnabled: muzeiEnabled ?? this.muzeiEnabled,
    shuffleSeed: shuffleSeed ?? this.shuffleSeed,
    lastAppliedAt: lastAppliedAt ?? this.lastAppliedAt,
  );

  Map<String, Object?> toJson() => {
    'items': [for (final WallpaperItem item in items) item.toJson()],
    'folders': [for (final WallpaperFolder folder in folders) folder.toJson()],
    'history': [
      for (final WallpaperHistoryEntry entry in history) entry.toJson(),
    ],
    'currentItemId': currentItemId,
    'activeFolderId': activeFolderId,
    'autoplay': autoplay,
    'intervalSeconds': intervalSeconds,
    // Downgrade compatibility; seconds above wins.
    'intervalMinutes': intervalMinutes,
    'order': order.name,
    'target': target.name,
    'fit': fit.name,
    'blur': blur,
    'dim': dim,
    'muzeiEnabled': muzeiEnabled,
    'shuffleSeed': shuffleSeed,
    'lastAppliedAt': lastAppliedAt?.toIso8601String(),
  };

  static WallpapersState fromJson(Object? raw) {
    if (raw is! Map) return const WallpapersState();
    final Map<String, Object?> json = raw.cast<String, Object?>();
    List<T> list<T>(String key, T? Function(Object?) parse) => [
      if (json[key] case final List<Object?> values)
        for (final Object? value in values)
          if (parse(value) case final T parsed) parsed,
    ];
    return WallpapersState(
      items: list('items', WallpaperItem.fromJson),
      folders: list('folders', WallpaperFolder.fromJson),
      history: list('history', WallpaperHistoryEntry.fromJson),
      currentItemId: json['currentItemId'] as String?,
      activeFolderId: json['activeFolderId'] as String?,
      autoplay: json['autoplay'] == true,
      intervalSeconds: wallpaperIntervalSecondsFromJson(json),
      order: WallpaperOrder.values.firstWhere(
        (value) => value.name == json['order'],
        orElse: () => WallpaperOrder.sequential,
      ),
      target: WallpaperTarget.values.firstWhere(
        (value) => value.name == json['target'],
        orElse: () => WallpaperTarget.both,
      ),
      fit: WallpaperFit.values.firstWhere(
        (value) => value.name == json['fit'],
        orElse: () => WallpaperFit.cover,
      ),
      blur: ((json['blur'] as num?)?.toDouble() ?? 0).clamp(0, 1),
      dim: ((json['dim'] as num?)?.toDouble() ?? 0).clamp(0, 0.85),
      muzeiEnabled: json['muzeiEnabled'] == true,
      shuffleSeed: (json['shuffleSeed'] as num?)?.toInt() ?? 653,
      lastAppliedAt: DateTime.tryParse('${json['lastAppliedAt'] ?? ''}'),
    );
  }
}

/// Next item in the active folder. Sequential wraps in
/// folder order; shuffle is deterministic for a seed +
/// history length, never immediately repeating current
/// when the folder has another item.
WallpaperItem? nextWallpaperItem(WallpapersState state) {
  final List<WallpaperItem> items = state.itemsIn(state.activeFolder);
  if (items.isEmpty) return null;
  if (items.length == 1) return items.first;
  final int currentIndex = items.indexWhere(
    (item) => item.id == state.currentItemId,
  );
  if (state.order == WallpaperOrder.sequential) {
    return items[(currentIndex + 1) % items.length];
  }
  final Random random = Random(state.shuffleSeed + state.history.length * 7919);
  WallpaperItem next = items[random.nextInt(items.length)];
  if (next.id == state.currentItemId) {
    next = items[(items.indexOf(next) + 1) % items.length];
  }
  return next;
}

class WallpapersStore {
  WallpapersStore._();

  static final WallpapersStore instance = WallpapersStore._();
  static const String prefsKey = 'wallpapers.v1';
  static const String rotationTaskKey = 'wallpapers-rotation';

  final ValueNotifier<int> version = ValueNotifier<int>(0);
  Timer? _muzeiRefreshTimer;
  WallpapersState _state = const WallpapersState();
  bool _loaded = false;

  WallpapersState get state => _state;

  Future<WallpapersState> load({bool force = false}) async {
    if (_loaded && !force) return _state;
    _loaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(prefsKey);
      _state = raw == null
          ? const WallpapersState()
          : WallpapersState.fromJson(jsonDecode(raw));
      if (_state.folders.isEmpty) {
        _state = _state.copyWith(
          folders: [
            WallpaperFolder(
              id: 'favorites',
              name: 'Favorites',
              createdAt: DateTime.now(),
            ),
          ],
          activeFolderId: 'favorites',
        );
        await _save(notify: false);
      }
    } on Object {
      _state = const WallpapersState();
    }
    version.value++;
    return _state;
  }

  Future<void> _save({bool notify = true}) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, jsonEncode(_state.toJson()));
    } on Object {
      // In-memory state still applies this run.
    }
    if (notify) version.value++;
  }

  Future<WallpapersState> update(
    WallpapersState Function(WallpapersState state) change,
  ) async {
    await load();
    final bool muzeiWasEnabled = _state.muzeiEnabled;
    _state = change(_state);
    await _save();
    if (Platform.isAndroid && (muzeiWasEnabled || _state.muzeiEnabled)) {
      _muzeiRefreshTimer?.cancel();
      _muzeiRefreshTimer = Timer(const Duration(milliseconds: 600), () {
        unawaited(refreshMuzeiProvider());
      });
    }
    return _state;
  }

  String _newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';

  Future<WallpaperFolder> createFolder(String name) async {
    await load();
    final WallpaperFolder folder = WallpaperFolder(
      id: _newId('folder'),
      name: name.trim().isEmpty ? 'Folder' : name.trim(),
      createdAt: DateTime.now(),
    );
    await update(
      (state) => state.copyWith(
        folders: [...state.folders, folder],
        activeFolderId: folder.id,
      ),
    );
    return folder;
  }

  Future<void> renameFolder(String id, String name) => update(
    (state) => state.copyWith(
      folders: [
        for (final WallpaperFolder folder in state.folders)
          folder.id == id ? folder.copyWith(name: name.trim()) : folder,
      ],
    ),
  );

  Future<void> deleteFolder(String id) => update((state) {
    final List<WallpaperFolder> folders = [
      for (final WallpaperFolder folder in state.folders)
        if (folder.id != id) folder,
    ];
    return state.copyWith(
      folders: folders,
      activeFolderId: state.activeFolderId == id
          ? (folders.isEmpty ? null : folders.first.id)
          : state.activeFolderId,
      clearActiveFolder: folders.isEmpty,
      autoplay: folders.isEmpty ? false : state.autoplay,
    );
  });

  /// Adds (or refreshes) an item and files it in [folderId]
  /// (active folder by default). Same post/download/manual
  /// identity never duplicates.
  Future<WallpaperItem> addItem(WallpaperItem item, {String? folderId}) async {
    await load();
    final WallpaperItem stored = await materializeWallpaperItem(item);
    await update((state) {
      final List<WallpaperItem> items = [
        for (final WallpaperItem existing in state.items)
          if (existing.id != stored.id) existing,
        stored,
      ];
      final String targetFolderId =
          folderId ??
          state.activeFolderId ??
          state.folders.firstOrNull?.id ??
          '';
      final List<WallpaperFolder> folders = [
        for (final WallpaperFolder folder in state.folders)
          if (folder.id == targetFolderId &&
              !folder.itemIds.contains(stored.id))
            folder.copyWith(itemIds: [...folder.itemIds, stored.id])
          else
            folder,
      ];
      return state.copyWith(items: items, folders: folders);
    });
    return stored;
  }

  Future<void> removeItem(String itemId, {String? folderId}) async {
    await load();
    final WallpaperItem? item = _state.itemById(itemId);
    await update((state) {
      if (folderId != null) {
        return state.copyWith(
          folders: [
            for (final WallpaperFolder folder in state.folders)
              folder.id == folderId
                  ? folder.copyWith(
                      itemIds: [
                        for (final String id in folder.itemIds)
                          if (id != itemId) id,
                      ],
                    )
                  : folder,
          ],
        );
      }
      return state.copyWith(
        items: [
          for (final WallpaperItem existing in state.items)
            if (existing.id != itemId) existing,
        ],
        folders: [
          for (final WallpaperFolder folder in state.folders)
            folder.copyWith(
              itemIds: [
                for (final String id in folder.itemIds)
                  if (id != itemId) id,
              ],
            ),
        ],
        clearCurrent: state.currentItemId == itemId,
      );
    });
    if (folderId == null && item != null && item.filePath.isNotEmpty) {
      try {
        final File file = File(item.filePath);
        if (await file.exists()) await file.delete();
      } on Object {}
    }
  }

  Future<void> moveItem(String itemId, int delta, {String? folderId}) =>
      update((state) {
        final String targetId = folderId ?? state.activeFolderId ?? '';
        return state.copyWith(
          folders: [
            for (final WallpaperFolder folder in state.folders)
              if (folder.id == targetId)
                folder.copyWith(itemIds: _moved(folder.itemIds, itemId, delta))
              else
                folder,
          ],
        );
      });

  static List<String> _moved(List<String> ids, String id, int delta) {
    final List<String> next = [...ids];
    final int index = next.indexOf(id);
    if (index < 0) return next;
    final int target = (index + delta).clamp(0, next.length - 1);
    next.removeAt(index);
    next.insert(target, id);
    return next;
  }

  Future<WallpaperResult> applyItem(
    WallpaperItem item, {
    bool live = false,
  }) async {
    await load();
    final WallpaperItem stored = await materializeWallpaperItem(item);
    if (stored.id != item.id || stored.filePath != item.filePath) {
      await update(
        (state) => state.copyWith(
          items: [
            for (final WallpaperItem existing in state.items)
              existing.id == stored.id ? stored : existing,
          ],
        ),
      );
    }
    final WallpaperResult result = live || stored.isAnimated
        ? await setLiveWallpaper(
            filePath: stored.filePath,
            kind: stored.kind.name,
            fit: _state.fit.name,
            blur: _state.blur,
            dim: _state.dim,
          )
        : await setBackgroundFromFile(
            stored.filePath,
            target: _state.target.name,
            fit: _state.fit.name,
            blur: _state.blur,
            dim: _state.dim,
          );
    if (result.success) {
      final DateTime now = DateTime.now();
      await update(
        (state) => state.copyWith(
          currentItemId: stored.id,
          lastAppliedAt: now,
          history: [
            WallpaperHistoryEntry(
              itemId: stored.id,
              appliedAt: now,
              target: state.target,
              live: live || stored.isAnimated,
            ),
            ...state.history,
          ].take(100).toList(),
        ),
      );
    }
    return result;
  }

  Future<WallpaperResult?> applyNext() async {
    await load();
    final WallpaperItem? next = nextWallpaperItem(_state);
    if (next == null) return null;
    return applyItem(next);
  }

  Future<void> clearHistory() =>
      update((state) => state.copyWith(history: const []));
}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

/// Copies/downloads the complete media into app support so
/// rotation, live wallpaper and Muzei work offline and do
/// not depend on a temporary picker/SAF grant.
Future<WallpaperItem> materializeWallpaperItem(WallpaperItem item) async {
  if (item.filePath.isNotEmpty &&
      !item.filePath.startsWith('content://') &&
      File(item.filePath).existsSync() &&
      item.filePath.contains('wallpapers')) {
    return item;
  }
  final Directory support = await getApplicationSupportDirectory();
  final Directory dir = Directory(p.join(support.path, 'wallpapers'));
  await dir.create(recursive: true);
  final String ext = item.ext.isNotEmpty
      ? item.ext
      : wallpaperExtOf(
          item.filePath.isNotEmpty ? item.filePath : item.mediaUrl,
        );
  final String safeId = item.id.replaceAll(RegExp(r'[^A-Za-z0-9_.-]+'), '_');
  final File target = File(
    p.join(dir.path, ext.isEmpty ? safeId : '$safeId.$ext'),
  );
  if (await target.exists() && await target.length() > 0) {
    return item.copyWith(filePath: target.path);
  }
  final Uint8List bytes;
  if (item.filePath.startsWith('content://')) {
    bytes = await SafStream().readFileBytes(item.filePath);
  } else if (item.filePath.isNotEmpty && File(item.filePath).existsSync()) {
    bytes = await File(item.filePath).readAsBytes();
  } else if (item.mediaUrl.startsWith('http')) {
    final Response<List<int>> response = await Dio().get<List<int>>(
      item.mediaUrl,
      options: Options(
        responseType: ResponseType.bytes,
        headers: mediaHttpHeaders(item.mediaUrl),
      ),
    );
    bytes = Uint8List.fromList(response.data ?? const []);
  } else {
    throw StateError('Wallpaper has no readable file or media URL.');
  }
  if (bytes.isEmpty) throw StateError('Wallpaper file is empty.');
  await target.writeAsBytes(bytes, flush: true);
  return item.copyWith(filePath: target.path);
}

WallpaperItem? wallpaperItemFromPost(
  Post post, {
  required String host,
  required String postUrl,
}) {
  final String media = post.file ?? post.sample ?? '';
  final String ext = post.ext.isNotEmpty ? post.ext : wallpaperExtOf(media);
  final WallpaperMediaKind? kind = wallpaperKindForExt(ext);
  if (kind == null || media.isEmpty) return null;
  final String artist =
      (post.tags['artist']?.firstOrNull ?? post.uploaderName ?? '').trim();
  return WallpaperItem(
    id: 'post:$host:${post.id}',
    title: artist.isEmpty ? 'Post #${post.id}' : '$artist · #${post.id}',
    kind: kind,
    sourceKind: WallpaperSourceKind.post,
    mediaUrl: media.startsWith('http') ? media : '',
    filePath: media.startsWith('http') ? '' : media,
    thumbnailUrl: post.preview ?? post.sample ?? '',
    postUrl: postUrl,
    host: host,
    postId: post.id,
    artist: artist,
    ext: ext,
    nsfw: post.rating != Rating.s,
    createdAt: DateTime.now(),
  );
}

WallpaperItem? wallpaperItemFromDownload(StudioDownload download) {
  final String ext = '${download.metadata['ext'] ?? ''}'.isNotEmpty
      ? '${download.metadata['ext']}'
      : wallpaperExtOf(
          download.filePath.isNotEmpty ? download.filePath : download.url,
        );
  final WallpaperMediaKind? kind = wallpaperKindForExt(ext);
  if (kind == null) return null;
  final String media = download.filePath.isNotEmpty
      ? download.filePath
      : download.url;
  if (media.isEmpty) return null;
  return WallpaperItem(
    id: 'download:${download.id ?? media.hashCode.abs()}',
    title: download.title,
    kind: kind,
    sourceKind: WallpaperSourceKind.download,
    mediaUrl: media.startsWith('http') ? media : '',
    filePath: media.startsWith('http') ? '' : media,
    thumbnailUrl: download.imageUrl,
    postUrl: '${download.metadata['post_url'] ?? download.url}',
    host: download.source,
    postId: (download.metadata['post_id'] as num?)?.toInt(),
    artist:
        '${download.metadata['artist'] ?? download.metadata['uploader'] ?? ''}',
    ext: ext,
    nsfw: download.nsfw,
    createdAt: DateTime.now(),
  );
}

WallpaperItem? wallpaperItemFromManual({
  required String title,
  required String filePath,
  String mediaUrl = '',
}) {
  final String ext = wallpaperExtOf(filePath.isNotEmpty ? filePath : mediaUrl);
  final WallpaperMediaKind? kind = wallpaperKindForExt(ext);
  if (kind == null) return null;
  final String identity = filePath.isNotEmpty ? filePath : mediaUrl;
  return WallpaperItem(
    id: 'manual:${identity.hashCode.abs()}',
    title: title.trim().isEmpty ? p.basename(identity) : title.trim(),
    kind: kind,
    sourceKind: mediaUrl.isNotEmpty
        ? WallpaperSourceKind.url
        : WallpaperSourceKind.manual,
    mediaUrl: mediaUrl,
    filePath: filePath,
    ext: ext,
    createdAt: DateTime.now(),
  );
}
