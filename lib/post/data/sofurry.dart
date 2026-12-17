/// SoFurry submission parsing (guest site JSON).
///
/// List reads (`/api/profile?handle=…&tab=gallery|likes|folder`)
/// answer `{submissions: {data: [...], hasNextPage: bool}}`;
/// the detail (`/s/<id>.data`) answers a Remix/devalue-packed
/// payload that [soFurryUnpack] expands before the submission
/// object is located. Shapes follow the gallery-dl extractor's
/// verified fields: `id`, `title`, `description` (HTML),
/// `type`, `rating`, `privacy`, `publishedAt`, `tags`, `likes`,
/// `views`, `author {handle, username, avatarUrl}`, `thumbUrl`,
/// `coverUrl`, `folders [{id, name, prev, next}]` and
/// `content [{displayUrl, extension, meta {width, height,
/// wordCount}}]`.
///
/// Writing submissions (Short Story / Book) map like any other
/// post: cover as preview, text found in the payload in the
/// description, and the canonical link as source. That is the
/// Writing import for this build — no fanfic/story system yet.
/// Multi-file submissions become a parent plus one child post
/// per extra file. Adult submissions are hidden from guests by
/// the site (404); nothing here bypasses rating or privacy, and
/// the download endpoint is never used to dodge
/// `allowDownloads`.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('SoFurry');

/// A SoFurry author folder, treated in the app as a synthetic
/// pool (Okami, 2026-12-09). Its identity is the folder id
/// string plus owner handle — never a numeric pool id: the
/// old hashed `pools` entry rendered as a warning tile with a
/// fake `#898628302` title because no such pool exists.
class SoFurryFolderPool {
  const SoFurryFolderPool({
    required this.id,
    required this.username,
    required this.title,
    required this.url,
    this.count,
    this.cover,
    this.description = '',
  });

  final String id;
  final String username;
  final String title;
  final String url;
  final int? count;
  final String? cover;
  final String description;

  String get poolKey => 'sf-folder:$username:$id';

  SoFurryFolderPool copyWith({
    String? title,
    int? count,
    String? cover,
    String? description,
  }) => SoFurryFolderPool(
    id: id,
    username: username,
    title: title ?? this.title,
    url: url,
    count: count ?? this.count,
    cover: cover ?? this.cover,
    description: description ?? this.description,
  );
}

/// Parses a SoFurry folder URL
/// (`/u/<handle>/gallery?folder=<id>`), or null otherwise.
SoFurryFolderPool? parseSoFurryFolderUrl(
  String url, {
  String? title,
  int? count,
  String? cover,
}) {
  final SoFurryLink? link = parseSoFurryLink(url);
  if (link == null || link.kind != 'folder') return null;
  final String name = (title ?? '').trim();
  return SoFurryFolderPool(
    id: link.folderId!,
    username: link.handle!,
    title: name.isEmpty ? 'SoFurry folder' : name,
    url: link.url,
    count: count,
    cover: cover,
  );
}

final Map<int, List<SoFurryFolderPool>> _soFurryFoldersByPost = {};

/// Folders a fetched submission belongs to, recorded when its
/// detail was parsed (the Post model has no folder field, and
/// overloading `pools` invented a numeric pool that does not
/// exist — the warning tile Okami reported).
List<SoFurryFolderPool> soFurryFoldersForPost(int postId) =>
    _soFurryFoldersByPost[postId] ?? const [];

/// Records [folders] for [postId] (detail/list parsers; tests).
void registerSoFurryFoldersForPost(
  int postId,
  List<SoFurryFolderPool> folders,
) {
  if (folders.isEmpty) return;
  // Merge instead of replacing: a list row may know the cover
  // while the detail knows the count/description (or the
  // other way round), and neither read may erase the other.
  final Map<String, SoFurryFolderPool> byKey = {
    for (final SoFurryFolderPool folder
        in _soFurryFoldersByPost[postId] ?? const <SoFurryFolderPool>[])
      folder.poolKey: folder,
  };
  for (final SoFurryFolderPool folder in folders) {
    final SoFurryFolderPool? known = byKey[folder.poolKey];
    byKey[folder.poolKey] = known == null
        ? folder
        : known.copyWith(
            title:
                known.title == 'SoFurry folder' &&
                    folder.title != 'SoFurry folder'
                ? folder.title
                : known.title,
            count: folder.count ?? known.count,
            cover: folder.cover ?? known.cover,
            description: folder.description.isNotEmpty
                ? folder.description
                : known.description,
          );
  }
  _soFurryFoldersByPost[postId] = byKey.values.toList();
}

/// Every folder pool detected so far in this run — from post
/// details, likes/gallery list rows and artist pages —
/// deduped by pool identity. The Pools page lists these next
/// to the account's own folders: a pool the detail already
/// detected (Okami, 2026-12-11: "Carnal Beast" on an
/// undeadkitty13 post) must not be missing there behind a
/// "No folders yet" that only counted own folders.
List<SoFurryFolderPool> soFurryDetectedFolderPools() {
  final Map<String, SoFurryFolderPool> byKey = {};
  for (final List<SoFurryFolderPool> folders in _soFurryFoldersByPost.values) {
    for (final SoFurryFolderPool folder in folders) {
      final SoFurryFolderPool? known = byKey[folder.poolKey];
      byKey[folder.poolKey] = known == null
          ? folder
          : known.copyWith(
              title:
                  known.title == 'SoFurry folder' &&
                      folder.title != 'SoFurry folder'
                  ? folder.title
                  : known.title,
              count: folder.count ?? known.count,
              cover: folder.cover ?? known.cover,
              description: folder.description.isNotEmpty
                  ? folder.description
                  : known.description,
            );
    }
  }
  final List<SoFurryFolderPool> pools = byKey.values.toList()
    ..sort((a, b) {
      final int byArtist = a.username.toLowerCase().compareTo(
        b.username.toLowerCase(),
      );
      return byArtist != 0
          ? byArtist
          : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
  return pools;
}

int? _intOrNull(Object? value) =>
    value is num ? value.round() : int.tryParse(value?.toString() ?? '');

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<Object?> _list(Object? value) => value is List ? value : const [];

/// Normalizes a SoFurry media URL from JSON or HTML. The
/// author route returns absolute `sofurryfiles.com` URLs,
/// while browse HTML may carry root-relative,
/// protocol-relative or srcset URLs; all become the same
/// absolute form the working author grid uses. Placeholder
/// data/blob URLs are not media.
String? soFurryMediaUrl(Object? value) {
  final String? raw = value is Map
      ? _string(value['url']) ?? _string(value['src']) ?? _string(value['href'])
      : _string(value);
  if (raw == null) return null;
  final String cleaned = raw.replaceAll('&amp;', '&').trim();
  final String lower = cleaned.toLowerCase();
  if (lower.startsWith('data:') ||
      lower.startsWith('blob:') ||
      lower.startsWith('javascript:') ||
      lower.startsWith('about:')) {
    return null;
  }
  final Uri? uri = Uri.tryParse(cleaned);
  if (uri == null) return null;
  if (uri.hasScheme) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.scheme == 'http' &&
        (isSoFurryHost(uri.host) || uri.host.endsWith('sofurryfiles.com'))) {
      return uri.replace(scheme: 'https').toString();
    }
    return cleaned;
  }
  return Uri.parse(soFurryBaseUrl).resolve(cleaned).toString();
}

String? _firstMediaUrl(Map<String, dynamic> item, List<String> keys) {
  for (final String key in keys) {
    final String? url = soFurryMediaUrl(item[key]);
    if (url != null) return url;
  }
  return null;
}

/// Preview/sample must be an image: a music/video file URL
/// as preview renders as a broken tile (source icon) after
/// opening/returning (Okami, 2026-12-09).
String? soFurryImagePreview(String? url) {
  if (url == null) return null;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  const List<String> media = [
    '.mp3',
    '.ogg',
    '.wav',
    '.flac',
    '.m4a',
    '.aac',
    '.mp4',
    '.webm',
    '.mov',
    '.mkv',
    '.avi',
  ];
  return media.any(path.endsWith) ? null : url;
}

const Set<String> _soFurryVideoExts = {
  'mp4',
  'webm',
  'mov',
  'mkv',
  'avi',
  'm3u8',
  'gif',
};
const Set<String> _soFurryAudioExts = {
  'mp3',
  'ogg',
  'oga',
  'opus',
  'wav',
  'flac',
  'm4a',
  'aac',
};
const Set<String> _soFurryWebExts = {
  'swf',
  'glb',
  'gltf',
  'obj',
  'stl',
  'fbx',
  'html',
};
const Set<String> _soFurryImageExts = {
  'jpg',
  'jpeg',
  'png',
  'webp',
  'bmp',
  'avif',
};

Object? _soFurryTypeValue(Map<String, dynamic> item) =>
    item['type'] ??
    item['typeId'] ??
    item['type_id'] ??
    item['submissionType'] ??
    item['submissionTypeId'] ??
    item['submission_type'] ??
    item['contentType'] ??
    item['content_type'] ??
    item['mediaType'] ??
    item['media_type'] ??
    item['kind'];

Object? _soFurryCategoryValue(Map<String, dynamic> item) =>
    item['category'] ??
    item['categoryId'] ??
    item['category_id'] ??
    item['categoryName'] ??
    item['category_name'];

/// Explicit non-writing kind (artwork/photo/comic/video/
/// music/web by name or served id): a description or a
/// stray word count on such a post never makes it writing.
bool _soFurryExplicitNonWriting(Map<String, dynamic> item) {
  final Object? type = _soFurryTypeValue(item);
  final Object? category = _soFurryCategoryValue(item);
  if (soFurryIsMusic(type, category) ||
      soFurryIsVideo(type, category) ||
      soFurryIsWeb(type, category)) {
    return true;
  }
  bool imageKind(Object? value) {
    if (value is num) {
      return const {10, 11, 12, 13, 19, 30, 31, 32, 39}.contains(value.round());
    }
    final Set<String> tokens = value
        .toString()
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .toSet();
    return tokens.intersection(const {
      'artwork',
      'photo',
      'photography',
      'comic',
      'image',
      'picture',
      '10',
      '11',
      '12',
      '13',
      '19',
      '30',
      '31',
      '32',
      '39',
    }).isNotEmpty;
  }

  return imageKind(type) || imageKind(category);
}

/// Writing evidence for one item/submission: explicit
/// story type/category (name or id), or a served word
/// count with no explicit non-writing kind. Browse items
/// carry `wordCount` only on stories (HAR 2026-12-10);
/// writings with a custom cover were shown with the image
/// badge because only the cover file was considered
/// (phone evidence 2026-12-10, capture 1000115320).
bool _soFurryWritingEvidence(
  Map<String, dynamic> item, [
  Map<String, dynamic> file = const {},
]) {
  if (_soFurryExplicitNonWriting(item)) return false;
  if (soFurryIsWriting(_soFurryTypeValue(item), _soFurryCategoryValue(item))) {
    return true;
  }
  final int? words =
      _intOrNull(item['wordCount']) ??
      _intOrNull(item['word_count']) ??
      _intOrNull(_map(file['meta'])['wordCount']) ??
      _intOrNull(file['wordCount']);
  return words != null && words > 0;
}

/// A served content file that is itself a real image (image
/// extension plus real dimensions, no writing body/word
/// count), as opposed to a Writing post's JPG cover. A normal
/// image post with a description was marked writing/txt and
/// kept its thumbnail instead of the full image (phone
/// evidence 2026-12-09, sofurry.com/s/nrXVYwje).
bool _soFurryRealImageFile(Map<String, dynamic> file, String displayExt) {
  // GIFs are real image files here too (Video category, but
  // never writing/txt with a thumbnail instead of the full
  // GIF; phone evidence 2026-12-09).
  if (!_soFurryImageExts.contains(displayExt) && displayExt != 'gif') {
    return false;
  }
  final Map<String, dynamic> meta = _map(file['meta']);
  final bool hasDimensions =
      (_intOrNull(meta['width']) ?? _intOrNull(file['width'])) != null &&
      (_intOrNull(meta['height']) ?? _intOrNull(file['height'])) != null;
  if (!hasDimensions) return false;
  if (_intOrNull(meta['wordCount']) != null) return false;
  for (final String key in const ['text', 'body', 'content', 'html']) {
    if (_string(file[key]) != null) return false;
  }
  return true;
}

const List<String> _thumbKeys = [
  'thumbUrl',
  'thumbnailUrl',
  'thumb_url',
  'thumbnail_url',
  'previewUrl',
  'preview_url',
  'thumb',
  'thumbnail',
  'preview',
];
const List<String> _coverKeys = [
  'coverUrl',
  'cover_url',
  'cover',
  'imageUrl',
  'image_url',
  'image',
];
const List<String> _displayKeys = [
  'fullUrl',
  'full_url',
  'originalUrl',
  'original_url',
  'largeUrl',
  'large_url',
  'displayUrl',
  'display_url',
  'fileUrl',
  'file_url',
  'mediaUrl',
  'media_url',
  'url',
];
const List<String> _avatarKeys = [
  'avatarUrl',
  'avatar_url',
  'avatar',
  'iconUrl',
  'icon_url',
];

String _extensionOf(String? url, String fallback) {
  if (url == null) return fallback;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

String _htmlToText(String? html) {
  if (html == null || html.trim().isEmpty) return '';
  final String withBreaks = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n');
  return parse(withBreaks).body?.text.trim() ?? '';
}

DateTime _date(Object? value) {
  if (value is Map) {
    for (final String key in const [
      'iso',
      'iso8601',
      'date',
      'datetime',
      'timestamp',
      'epoch',
      'unix',
      'value',
      'text',
      'label',
    ]) {
      final DateTime nested = _date(_map(value)[key]);
      if (nested.millisecondsSinceEpoch != 0) return nested;
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }
  if (value is num) {
    // Seconds or milliseconds since epoch.
    final int ms = value > 100000000000
        ? value.round()
        : (value * 1000).round();
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }
  final String text = value?.toString().trim() ?? '';
  final num? epoch = num.tryParse(text);
  if (epoch != null && epoch > 100000000) return _date(epoch);
  return parseServedDate(text) ?? DateTime.fromMillisecondsSinceEpoch(0);
}

const List<String> _soFurryDateKeys = [
  'publishedAt',
  'published_at',
  'published',
  'createdAt',
  'created_at',
  'created',
  'submittedAt',
  'submitted_at',
  'uploadedAt',
  'uploaded_at',
  'uploadDate',
  'datePublished',
  'dateCreated',
  'postedAt',
  'posted_at',
  'timestamp',
  'time',
  'date',
];

DateTime _soFurryDate(Map<String, dynamic> item) {
  for (final String key in _soFurryDateKeys) {
    final DateTime date = _date(item[key]);
    if (date.millisecondsSinceEpoch != 0) return date;
  }
  for (final String key in const ['dates', 'timestamps', 'meta', 'stats']) {
    final Map<String, dynamic> nested = _map(item[key]);
    for (final String dateKey in _soFurryDateKeys) {
      final DateTime date = _date(nested[dateKey]);
      if (date.millisecondsSinceEpoch != 0) return date;
    }
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}

Rating _rating(Object? value) => switch (soFurryRatingName(value)) {
  'q' => Rating.q,
  'e' => Rating.e,
  _ => Rating.s,
};

List<String> _tags(Object? value) {
  final List<String> tags = [];
  for (final Object? item in _list(value)) {
    final String? raw = item is Map
        ? _string(item['name']) ?? _string(item['tag'])
        : _string(item?.toString());
    if (raw == null) continue;
    final String tag = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

int _stat(Map<String, dynamic> item, List<String> keys) {
  for (final String key in keys) {
    final int? value = _intOrNull(item[key]);
    if (value != null) return value;
  }
  final Map<String, dynamic> stats = _map(item['stats']);
  for (final String key in keys) {
    final int? value = _intOrNull(stats[key]);
    if (value != null) return value;
  }
  return 0;
}

bool _boolStat(Map<String, dynamic> item, List<String> keys) {
  for (final String key in keys) {
    final Object? value = item[key];
    if (value == true || value == 1 || value == 'true') return true;
  }
  return false;
}

DateTime? _dateOrNull(Object? value) {
  final DateTime date = _date(value);
  return date.millisecondsSinceEpoch == 0 ? null : date;
}

DateTime _dateOrFallback(Object? value, DateTime? fallback) {
  final DateTime date = _date(value);
  return date.millisecondsSinceEpoch == 0 && fallback != null ? fallback : date;
}

/// Author avatars seen in list/detail/profile payloads, by
/// handle. The Post model carries no avatar field, so the
/// detail artist row reads it back from here (same registry
/// pattern as the submission refs).
final Map<String, String> _soFurryAvatars = {};

String? soFurryAvatarForHandle(String? handle) =>
    handle == null ? null : _soFurryAvatars[handle.toLowerCase()];

void _registerSoFurryAvatar(String? handle, Map<String, dynamic> author) {
  if (handle == null || handle.isEmpty) return;
  final String? avatar = _firstMediaUrl(author, _avatarKeys);
  if (avatar != null) {
    _soFurryAvatars[handle.toLowerCase()] = avatar;
    registerAuthorAvatar(
      host: 'sofurry.com',
      username: handle,
      avatarUrl: avatar,
    );
  }
}

/// Expands a SoFurry `.data` payload.
///
/// The live route answers Remix turbo-stream: a slot table
/// whose objects are `{"_<key slot>": <value slot>}`, arrays
/// are slot references, negative slots are sentinels and
/// `["D", iso]`-style lists are tagged values. The previous
/// decoder treated those keys literally, so no submission
/// object was ever found and detail fell back to the list
/// partial (epoch date, 400x400, zero stats, no artist —
/// phone evidence 2026-12-09). Older devalue-style packed
/// payloads (plain keys, index values) still unpack, and
/// plain objects/arrays pass through recursively.
Object? soFurryUnpack(Object? data) {
  Object? root = data;
  if (root is String) {
    final String text = root.trim();
    if (text.startsWith('[') || text.startsWith('{')) {
      try {
        // Turbo-stream bodies may stream deferred promises
        // after the slot table as `P<slot>:[...]` lines. The
        // deferred table continues the main slot numbering
        // and resolves the `["P", slot]` placeholder (browse
        // HAR 2026-12-10: resultsPromise only arrives there
        // on the first page).
        final List<String> lines = text.split('\n');
        root = jsonDecode(lines.first);
        if (root is List) {
          final List<Object?> table = List<Object?>.of(root);
          for (final String line in lines.skip(1)) {
            final RegExpMatch? match = RegExp(
              r'^P(\d+):(.*)$',
            ).firstMatch(line.trim());
            if (match == null) continue;
            final int slot = int.parse(match.group(1)!);
            final Object? deferred = jsonDecode(match.group(2)!);
            if (deferred is! List || slot >= table.length) continue;
            final int start = table.length;
            table.addAll(deferred);
            table[slot] = ['Z', start];
          }
          root = table;
        }
      } on Object {
        return data;
      }
    } else {
      return data;
    }
  }
  if (root is List && root.isNotEmpty) {
    if (_looksTurboStream(root)) return _unpackTurboStream(root);
    if ((root.first is Map || root.first is List || root.first is num) &&
        _looksPacked(root)) {
      return _unpackPacked(root);
    }
  }
  return root;
}

bool _looksTurboStream(List<Object?> table) {
  bool scan(Object? value, int depth) {
    if (depth > 4) return false;
    if (value is Map) {
      return value.keys.any(
            (key) => RegExp(r'^_\d+$').hasMatch(key.toString()),
          ) ||
          value.values.any((item) => scan(item, depth + 1));
    }
    if (value is List) {
      return value.any((item) => scan(item, depth + 1));
    }
    return false;
  }

  return scan(table.first, 0);
}

Object? _unpackTurboStream(List<Object?> table) {
  final Map<int, Object?> done = {};
  late final Object? Function(int) resolve;
  Object? resolveTagged(int slot, List<Object?> entry) {
    final String tag = entry.first as String;
    final List<Object?> args = entry.skip(1).toList();
    Object? out;
    switch (tag) {
      case 'D': // Date, kept as its ISO-8601 string.
      case 'U': // URL, kept as a plain string.
      case 'Y': // Symbol.for(x) -> its string key.
        out = args.isEmpty ? null : args.first;
      case 'B': // BigInt.
        out = args.isEmpty ? null : int.tryParse(args.first.toString());
      case 'R': // RegExp.
        out = {
          'pattern': args.isEmpty ? '' : args.first,
          'flags': args.length > 1 ? args[1] : '',
        };
      case 'S': // Set -> list of slot references.
        final List<Object?> list = [];
        done[slot] = list;
        for (final Object? ref in args) {
          list.add(ref is num ? resolve(ref.round()) : ref);
        }
        return list;
      case 'M': // Map -> dict of key/value slot pairs.
        final Map<String, Object?> map = {};
        done[slot] = map;
        for (int i = 0; i + 1 < args.length; i += 2) {
          final Object? key = args[i] is num
              ? resolve((args[i] as num).round())
              : args[i];
          final Object? value = args[i + 1] is num
              ? resolve((args[i + 1] as num).round())
              : args[i + 1];
          map[key.toString()] = value;
        }
        return map;
      case 'N': // Null-prototype object.
        final Map<String, Object?> map = {};
        done[slot] = map;
        if (args.isNotEmpty && args.first is Map) {
          for (final MapEntry<Object?, Object?> entry
              in (args.first as Map).entries) {
            final String keyRef = entry.key.toString();
            final Object? key = keyRef.startsWith('_')
                ? resolve(int.tryParse(keyRef.substring(1)) ?? -1)
                : keyRef;
            map[key.toString()] = entry.value is num
                ? resolve((entry.value as num).round())
                : entry.value;
          }
        }
        return map;
      case 'Z': // Alias to another slot.
        out = args.isNotEmpty && args.first is num
            ? resolve((args.first as num).round())
            : null;
      default:
        out = null;
    }
    done[slot] = out;
    return out;
  }

  resolve = (int slot) {
    // Negative slots are sentinels: -1 gap, -5 null,
    // -7 undefined, -2/-3/-4/-6 non-finite numbers.
    if (slot < 0) return null;
    if (done.containsKey(slot)) return done[slot];
    if (slot >= table.length) return null;
    final Object? entry = table[slot];
    if (entry is Map) {
      final Map<String, Object?> out = {};
      done[slot] = out;
      for (final MapEntry<Object?, Object?> pair in entry.entries) {
        final String keyRef = pair.key.toString();
        final Object? key = keyRef.startsWith('_')
            ? resolve(int.tryParse(keyRef.substring(1)) ?? -1)
            : keyRef;
        out[key.toString()] = pair.value is num
            ? resolve((pair.value as num).round())
            : pair.value;
      }
      return out;
    }
    if (entry is List) {
      if (entry.isNotEmpty && entry.first is String) {
        return resolveTagged(slot, entry);
      }
      final List<Object?> out = [];
      done[slot] = out;
      for (final Object? ref in entry) {
        out.add(ref is num ? resolve(ref.round()) : ref);
      }
      return out;
    }
    done[slot] = entry;
    return entry;
  };
  return resolve(0);
}

bool _looksPacked(List<Object?> data) {
  bool scan(Object? value, int depth) {
    if (depth > 6) return false;
    if (value is Map) {
      return value.values.any(
        (item) =>
            (item is num && item >= -1 && item < data.length) ||
            scan(item, depth + 1),
      );
    }
    if (value is List) {
      return value.any(
        (item) =>
            (item is num && item >= -1 && item < data.length) ||
            scan(item, depth + 1),
      );
    }
    return false;
  }

  return scan(data.first, 0);
}

Object? _unpackPacked(List<Object?> data) {
  final Set<int> visiting = {};
  late final Object? Function(Object?, {bool topLevel}) resolveValue;
  Object? resolveIndex(int index) {
    if (index < 0 || index >= data.length) return null;
    if (!visiting.add(index)) return null;
    final Object? resolved = resolveValue(data[index], topLevel: true);
    visiting.remove(index);
    return resolved;
  }

  resolveValue = (Object? value, {bool topLevel = false}) {
    if (value is num && !topLevel) {
      if (value == value.roundToDouble() &&
          value >= -1 &&
          value < data.length) {
        return resolveIndex(value.round());
      }
      return value;
    }
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), resolveValue(item)),
      );
    }
    if (value is List) {
      if (value.isNotEmpty && value.first is String) {
        final String kind = value.first as String;
        if (kind == 'Date' && value.length > 1) return value[1];
        if ((kind == 'Set' || kind == 'Array') && value.length > 1) {
          return resolveValue(value[1]);
        }
      }
      return value.map(resolveValue).toList();
    }
    return value;
  };

  return resolveIndex(0);
}

/// Finds the submission object inside an unpacked detail
/// payload: the map carrying an `id` plus submission fields
/// (`title`/`content`/`author`), preferring one whose id
/// matches [submissionId] when given.
Map<String, dynamic>? soFurrySubmissionFromPayload(
  Object? payload, {
  String? submissionId,
}) {
  Map<String, dynamic>? best;
  int bestScore = -1;
  void visit(Object? value, int depth) {
    if (depth > 12) return;
    if (value is Map) {
      final Map<String, dynamic> map = _map(value);
      final String? id = map['id']?.toString();
      int score = 0;
      if (id != null && id.isNotEmpty) score++;
      if (map.containsKey('title')) score++;
      if (map.containsKey('content')) score += 2;
      if (map.containsKey('author')) score += 2;
      if (map.containsKey('rating')) score++;
      if (map.containsKey('thumbUrl') || map.containsKey('coverUrl')) score++;
      if (submissionId != null && id == submissionId) score += 10;
      if (score >= 4 && score > bestScore) {
        best = map;
        bestScore = score;
      }
      for (final Object? item in map.values) {
        visit(item, depth + 1);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        visit(item, depth + 1);
      }
    }
  }

  Object? root = payload;
  if (root is String) {
    // The .data route sometimes answers a JSON-encoded string
    // or the full HTML page instead of the packed payload
    // (phone evidence 2026-12-08: Home images loaded but
    // opening failed as unavailable). Decode/extract before
    // giving up.
    final String text = root.trim();
    if (text.startsWith('{') || text.startsWith('[')) {
      root = text;
    } else if (text.contains('<')) {
      root = _soFurryEmbeddedJson(text);
    }
  }
  visit(soFurryUnpack(root), 0);
  return best;
}

/// Embedded JSON/devalue payloads inside a SoFurry HTML page
/// (script tags), as one list for the submission search.
List<Object?> _soFurryEmbeddedJson(String html) {
  final List<Object?> found = [];
  final document = parse(html);
  for (final script in document.querySelectorAll('script')) {
    final String text = script.text.trim();
    final int start = text.indexOf('[');
    final String candidate = text.startsWith('{') || text.startsWith('[')
        ? text.split('\n').first
        : start >= 0
        ? text.substring(start).split('\n').first
        : '';
    if (candidate.isEmpty) continue;
    try {
      found.add(jsonDecode(candidate));
    } on Object {
      continue;
    }
  }
  return found;
}

/// Detail fallback from the submission HTML page itself, for
/// when `/s/<id>.data` answers without the submission even
/// though the account can see it in the grid: embedded payload
/// first, then OpenGraph title/image merged onto the cached
/// list post. Throws a distinguished [SoFurryException] when
/// the page itself says Adult/login-gated vs not found.
List<Post> soFurryPostsFromDetailHtml(
  String html, {
  required String submissionId,
  Post? listPost,
  bool signedIn = false,
}) {
  final Map<String, dynamic>? submission = soFurrySubmissionFromPayload(
    html,
    submissionId: submissionId,
  );
  if (submission != null) {
    return soFurryPostsFromDetail(
      [submission],
      submissionId: submissionId,
      listPost: listPost,
      signedIn: signedIn,
    );
  }
  final document = parse(html);
  String? meta(String property) => document
      .querySelector('meta[property="$property"]')
      ?.attributes['content']
      ?.trim();
  // The full image, not the grid thumbnail: the largest
  // srcset/img candidate on the page wins over og:image,
  // which SoFurry may serve at thumbnail size.
  final String? image =
      _soFurryLargestHtmlImage(document) ?? soFurryMediaUrl(meta('og:image'));
  final String? title = meta('og:title');
  // Author byline: prefer a /u/<handle> link whose text is not
  // navigation chrome; register its avatar image when present.
  String? htmlHandle;
  String? htmlAvatar;
  const Set<String> navLabels = {
    'profile',
    'my profile',
    'account',
    'settings',
    'home',
    'browse',
    'upload',
    'log in',
    'sign up',
    'logout',
    'messages',
    'notifications',
  };
  for (final anchor in document.querySelectorAll('a[href]')) {
    final RegExpMatch? match = RegExp(
      r'/u/([A-Za-z0-9_.-]+)',
    ).firstMatch(anchor.attributes['href'] ?? '');
    if (match == null) continue;
    final String label = anchor.text
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    if (navLabels.contains(label)) continue;
    htmlHandle = match.group(1);
    for (final img in anchor.querySelectorAll('img[src]')) {
      final String src = img.attributes['src'] ?? '';
      if (src.toLowerCase().contains('avatar')) htmlAvatar = src;
    }
    break;
  }
  if (htmlHandle != null && htmlAvatar != null) {
    _registerSoFurryAvatar(htmlHandle, {'avatarUrl': htmlAvatar});
  }
  final String pageText = (document.body?.text ?? '').replaceAll(
    RegExp(r'\s+'),
    ' ',
  );
  int statOf(List<String> names) {
    for (final String name in names) {
      final RegExpMatch? m = RegExp(
        '([\\d,]+)\\s+$name\\b',
        caseSensitive: false,
      ).firstMatch(pageText);
      final int? v = m == null
          ? null
          : int.tryParse(m.group(1)!.replaceAll(',', ''));
      if (v != null) return v;
    }
    return 0;
  }

  final DateTime? htmlDate = _dateOrNull(
    document.querySelector('time[datetime]')?.attributes['datetime'] ??
        meta('article:published_time'),
  );
  final RegExpMatch? dims = RegExp(
    r'\b(\d{2,5})\s*[x×]\s*(\d{2,5})\b',
  ).firstMatch(pageText);
  final List<String> htmlTags = [
    for (final anchor in document.querySelectorAll('a[href]'))
      if (RegExp(r'/tags?/').hasMatch(anchor.attributes['href'] ?? ''))
        anchor.text.trim(),
  ].where((t) => t.isNotEmpty && t.length <= 60).toSet().toList();
  final List<SoFurryFolderPool> htmlFolders = [];
  for (final anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final SoFurryFolderPool? folder = parseSoFurryFolderUrl(
      href.startsWith('http')
          ? href
          : Uri.parse(soFurryBaseUrl).resolve(href).toString(),
      title: anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
    );
    if (folder != null &&
        !htmlFolders.any((f) => f.poolKey == folder.poolKey)) {
      htmlFolders.add(folder);
    }
  }
  if (image != null && image.isNotEmpty) {
    final Post base =
        listPost ??
        Post(
          id: soFurryPostId(submissionId),
          file: image,
          sample: image,
          preview: image,
          width: 400,
          height: 400,
          ext: _extensionOf(image, 'png'),
          size: 0,
          variants: null,
          tags: const {'general': <String>[]},
          uploaderId: 0,
          uploaderName: htmlHandle,
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
          updatedAt: null,
          score: 0,
          vote: null,
          isDeleted: false,
          rating: Rating.e,
          favCount: 0,
          isFavorited: false,
          commentCount: 0,
          description: title ?? '',
          sources: [soFurryPostUrl(submissionId)],
          pools: null,
          relationships: const Relationships(
            parentId: null,
            hasChildren: false,
            hasActiveChildren: null,
            children: [],
          ),
        );
    final String? handle = htmlHandle ?? base.uploaderName;
    if (htmlFolders.isNotEmpty) {
      registerSoFurryFoldersForPost(base.id, htmlFolders);
    }
    // A full image with real dimensions on the page beats a
    // stale list txt: use the full image, not the writing
    // thumbnail (phone evidence 2026-12-09).
    final String imageExt = _extensionOf(image, '').toLowerCase();
    final bool realHtmlImage =
        (_soFurryImageExts.contains(imageExt) || imageExt == 'gif') &&
        dims != null;
    final bool mediaBase =
        !realHtmlImage &&
        (_soFurryVideoExts.contains(base.ext.toLowerCase()) ||
            _soFurryAudioExts.contains(base.ext.toLowerCase()) ||
            base.ext == 'txt');
    return [
      base.copyWith(
        file: mediaBase ? base.file : image,
        sample: mediaBase
            ? (soFurryImagePreview(base.sample) ??
                  soFurryImagePreview(base.preview) ??
                  soFurryImagePreview(image))
            : image,
        preview: realHtmlImage
            ? soFurryImagePreview(image)
            : soFurryImagePreview(base.preview) ??
                  soFurryImagePreview(base.sample) ??
                  soFurryImagePreview(image),
        ext: realHtmlImage ? imageExt : base.ext,
        width:
            int.tryParse(dims?.group(1) ?? '') ??
            (base.width != 400 ? base.width : 400),
        height:
            int.tryParse(dims?.group(2) ?? '') ??
            (base.height != 400 ? base.height : 400),
        uploaderName: handle,
        uploaderId: handle == null ? base.uploaderId : soFurryUserId(handle),
        createdAt:
            htmlDate ??
            (base.createdAt.millisecondsSinceEpoch == 0
                ? DateTime.fromMillisecondsSinceEpoch(1)
                : base.createdAt),
        score: statOf(const ['views', 'view']) != 0
            ? statOf(const ['views', 'view'])
            : base.score,
        favCount: statOf(const ['likes', 'like', 'favorites']) != 0
            ? statOf(const ['likes', 'like', 'favorites'])
            : base.favCount,
        commentCount: statOf(const ['comments', 'comment']) != 0
            ? statOf(const ['comments', 'comment'])
            : base.commentCount,
        tags: {
          'general': {
            ...(base.tags['general'] ?? const <String>[]),
            ...htmlTags,
          }.toList(),
          if (handle != null) 'artist': [handle],
        },
        description: base.description.isNotEmpty
            ? base.description
            : (title ?? ''),
        sources: [
          soFurryPostUrl(submissionId),
          if (handle != null) soFurryUserUrl(handle),
        ],
        // Non-null pools mark a completed detail. Without this
        // the merged post stayed a list partial and the detail
        // page showed its skeleton forever even though this
        // future had completed (phone evidence 2026-12-08).
        pools: const [],
      ),
    ];
  }
  final String lower = html.toLowerCase();
  final bool adultGated =
      lower.contains('adult content') ||
      lower.contains('sign in to view') ||
      lower.contains('log in to view');
  throw SoFurryException(
    adultGated
        ? (signedIn
              ? 'That SoFurry submission is Adult content this '
                    'account cannot see. Check the submission '
                    'and your account rating settings on SoFurry.'
              : 'That SoFurry submission is Adult content '
                    'hidden from guests. Sign in with a '
                    'Personal Access Token and try again.')
        : 'That SoFurry submission is unavailable (deleted or '
              'private). Check the submission on SoFurry.',
  );
}

/// The largest content image on a SoFurry submission page:
/// srcset candidates scored by their width descriptor, img
/// tags by their width attribute. Avatars, icons, logos and
/// thumbnails are chrome, never the submission file.
String? _soFurryLargestHtmlImage(dynamic document) {
  String? best;
  int bestScore = -1;
  bool chrome(String url) {
    final String lower = url.toLowerCase();
    return lower.contains('avatar') ||
        lower.contains('icon') ||
        lower.contains('logo') ||
        lower.contains('thumb');
  }

  void consider(String? raw, int score) {
    final String? url = soFurryMediaUrl(raw);
    if (url == null || chrome(url)) return;
    if (score > bestScore) {
      bestScore = score;
      best = url;
    }
  }

  for (final img in document.querySelectorAll('img')) {
    final String? srcset = img.attributes['srcset'];
    if (srcset != null) {
      for (final String candidate in srcset.split(',')) {
        final List<String> parts = candidate.trim().split(RegExp(r'\s+'));
        if (parts.isEmpty) continue;
        int score = 0;
        if (parts.length > 1) {
          score = int.tryParse(parts[1].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
        }
        consider(parts.first, score);
      }
    }
    consider(
      img.attributes['src'],
      int.tryParse(img.attributes['width'] ?? '') ?? 0,
    );
  }
  return best;
}

bool _isSubmissionItem(Map<String, dynamic> item) {
  final String? id = item['id']?.toString().trim();
  if (id == null || id.isEmpty) return false;
  return item.containsKey('title') ||
      item.containsKey('thumbUrl') ||
      item.containsKey('coverUrl') ||
      item.containsKey('author') ||
      item.containsKey('content');
}

/// The largest list of submission-shaped maps anywhere inside
/// [value] (browse/search payloads nest the list under route
/// data), or `null` when there is none. An explicitly empty
/// `submissions.data` list still counts as found, so a search
/// with no results reads as empty instead of failing.
List<Object?>? _findSubmissionList(Object? value, int depth) {
  if (depth > 10) return null;
  if (value is Map) {
    final Map<String, dynamic> map = _map(value);
    final Map<String, dynamic> submissions = _map(map['submissions']);
    if (submissions['data'] is List) return _list(submissions['data']);
    List<Object?>? best;
    for (final Object? item in map.values) {
      final List<Object?>? found = _findSubmissionList(item, depth + 1);
      if (found != null && (best == null || found.length > best.length)) {
        best = found;
      }
    }
    return best;
  }
  if (value is List) {
    final int shaped = value
        .where((item) => item is Map && _isSubmissionItem(_map(item)))
        .length;
    if (shaped > 0 && shaped >= value.length ~/ 2) return value;
    List<Object?>? best;
    for (final Object? item in value) {
      final List<Object?>? found = _findSubmissionList(item, depth + 1);
      if (found != null && (best == null || found.length > best.length)) {
        best = found;
      }
    }
    return best;
  }
  return null;
}

bool? _servedHasNextPage(Object? value, int depth) {
  if (depth > 10) return null;
  if (value is Map) {
    if (value['hasNextPage'] is bool) return value['hasNextPage'] as bool;
    final int? current = _intOrNull(value['currentPage']);
    final int? last = _intOrNull(value['lastPage']);
    if (current != null && last != null) return current < last;
    for (final Object? item in value.values) {
      final bool? found = _servedHasNextPage(item, depth + 1);
      if (found != null) return found;
    }
  }
  if (value is List) {
    for (final Object? item in value) {
      final bool? found = _servedHasNextPage(item, depth + 1);
      if (found != null) return found;
    }
  }
  return null;
}

/// One parsed list page: the posts on it, whether a next page
/// exists, and whether a submission list was found at all
/// (`foundList` false means the payload was not a list page,
/// e.g. a login or error payload with HTTP 200).
({List<Post> posts, bool hasNextPage, bool foundList}) soFurryListPageFromJson(
  Object? data,
) {
  final Object? unpacked = soFurryUnpack(data);
  final List<Object?>? items = _findSubmissionList(unpacked, 0);
  final List<Post> posts = [];
  for (final Object? item in items ?? const []) {
    final Post? post = soFurryPostFromItem(_map(item));
    if (post != null) posts.add(post);
  }
  return (
    posts: posts,
    // Browse serves 100/page with currentPage/lastPage
    // (HAR 2026-12-10); that metadata wins over the old
    // length guess, which invented a page after the last.
    hasNextPage: _servedHasNextPage(unpacked, 0) ?? posts.length >= 24,
    foundList: items != null,
  );
}

/// §338 Post Updates page (`/feed.data?tab=submissions`):
/// submissions nest as `{submissions: {data, total, perPage,
/// currentPage, lastPage}}` while the route-level
/// `hasNextPage` reads false even on page 1 of 6 (HAR
/// 2026-12-14), so pagination comes from currentPage/lastPage
/// and `followingPreview` (same rows, preview copy) is never
/// read as the listing.
({List<Post> posts, bool hasNextPage, bool foundList}) soFurryFeedPageFromJson(
  Object? data,
) {
  final Object? unpacked = soFurryUnpack(data);
  Map<String, dynamic>? submissions;
  void visit(Object? value, int depth) {
    if (submissions != null || depth > 8) return;
    if (value is Map) {
      final Map<String, dynamic> map = _map(value);
      final Map<String, dynamic> candidate = _map(map['submissions']);
      if (candidate['data'] is List) {
        submissions = candidate;
        return;
      }
      for (final Object? item in map.values) {
        visit(item, depth + 1);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        visit(item, depth + 1);
      }
    }
  }

  visit(unpacked, 0);
  if (submissions == null) {
    return (posts: const [], hasNextPage: false, foundList: false);
  }
  final List<Post> posts = [];
  for (final Object? item in _list(submissions!['data'])) {
    final Post? post = soFurryPostFromItem(_map(item));
    if (post != null) posts.add(post);
  }
  final int? current = _intOrNull(submissions!['currentPage']);
  final int? last = _intOrNull(submissions!['lastPage']);
  return (
    posts: posts,
    hasNextPage: current != null && last != null && current < last,
    foundList: true,
  );
}

/// §338 follow state from a profile `.data` payload: the
/// profile map for [handle] carries `isFollowing` (HAR
/// 2026-12-14). Null when no such profile/flag is served
/// (guest, unknown handle) — never guessed. The payload
/// carries no private-follow flag, so privacy is write-only.
bool? soFurryProfileIsFollowing(Object? payload, {required String handle}) {
  bool? found;
  void visit(Object? value, int depth) {
    if (found != null || depth > 8) return;
    if (value is Map) {
      final Map<String, dynamic> map = _map(value);
      final String? mapHandle = _string(map['handle']);
      if (mapHandle != null &&
          mapHandle.toLowerCase() == handle.toLowerCase() &&
          map['isFollowing'] is bool) {
        found = map['isFollowing'] as bool;
        return;
      }
      for (final Object? item in map.values) {
        visit(item, depth + 1);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        visit(item, depth + 1);
      }
    }
  }

  visit(soFurryUnpack(payload), 0);
  return found;
}

/// CSRF token from a `.data` payload's root data (the same
/// token the page meta carries), or null. Memory only: never
/// logged or persisted.
String? soFurryCsrfFromData(Object? payload) {
  String? found;
  void visit(Object? value, int depth) {
    if (found != null || depth > 6) return;
    if (value is Map) {
      final Map<String, dynamic> map = _map(value);
      found = _string(map['csrfToken']);
      if (found != null) return;
      for (final Object? item in map.values) {
        visit(item, depth + 1);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        visit(item, depth + 1);
      }
    }
  }

  visit(soFurryUnpack(payload), 0);
  return found;
}

/// Parses the server-rendered browse/search HTML: submission
/// cards link to `/s/<id>` with a thumbnail image. This is the
/// real browse surface (sofurry.com/browse) — the JSON
/// candidate routes answered nothing on device with PAT or
/// OAuth (phone evidence 2026-12-07), while the page itself
/// is what the site serves every visitor.
({List<Post> posts, bool hasNextPage, bool foundList}) soFurryListPageFromHtml(
  String html,
) {
  final document = parse(html);
  for (final script in document.querySelectorAll('script')) {
    final String text = script.text.trim();
    if (!text.startsWith('{') && !text.startsWith('[')) continue;
    try {
      final parsed = soFurryListPageFromJson(jsonDecode(text));
      if (parsed.foundList && parsed.posts.isNotEmpty) return parsed;
    } on Object {
      continue;
    }
  }
  String? srcsetUrl(String? srcset) {
    if (srcset == null || srcset.trim().isEmpty) return null;
    String? best;
    double bestScore = -1;
    for (final String candidate in srcset.split(',')) {
      final List<String> parts = candidate.trim().split(RegExp(r'\s+'));
      if (parts.isEmpty || parts.first.isEmpty) continue;
      double score = 1;
      if (parts.length > 1) {
        final String descriptor = parts[1].toLowerCase();
        score =
            double.tryParse(descriptor.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 1;
        if (descriptor.endsWith('x')) score *= 1000;
      }
      final String? url = soFurryMediaUrl(parts.first);
      if (url != null && score >= bestScore) {
        best = url;
        bestScore = score;
      }
    }
    return best;
  }

  String? elementMediaUrl(dynamic element) {
    final Map<Object, String> attrs = element.attributes;
    for (final String key in const [
      'src',
      'data-src',
      'data-original',
      'data-lazy-src',
      'data-url',
    ]) {
      final String? url = soFurryMediaUrl(attrs[key]);
      if (url != null) return url;
    }
    for (final String key in const ['srcset', 'data-srcset']) {
      final String? url = srcsetUrl(attrs[key]);
      if (url != null) return url;
    }
    final String? style = attrs['style'];
    if (style != null) {
      final RegExpMatch? match = RegExp(r'url\(([^)]+)\)').firstMatch(style);
      if (match != null) {
        return soFurryMediaUrl(
          match.group(1)!.replaceAll('"', '').replaceAll("'", '').trim(),
        );
      }
    }
    return null;
  }

  Set<String> submissionIdsIn(dynamic element) {
    final Set<String> ids = {};
    for (final anchor in element.querySelectorAll('a[href]')) {
      final String href = anchor.attributes['href'] ?? '';
      final RegExpMatch? match = RegExp(
        r'/s/([A-Za-z0-9_-]+)',
      ).firstMatch(href);
      if (match != null) ids.add(match.group(1)!);
    }
    return ids;
  }

  final Set<String> seen = {};
  final List<Post> posts = [];
  for (final anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final Uri? hrefUri = Uri.tryParse(href);
    if (hrefUri != null &&
        hrefUri.hasScheme &&
        hrefUri.host.isNotEmpty &&
        !isSoFurryHost(hrefUri.host)) {
      continue;
    }
    final RegExpMatch? match = RegExp(r'/s/([A-Za-z0-9_-]+)').firstMatch(href);
    if (match == null) continue;
    final String id = match.group(1)!;
    if (!seen.add(id)) continue;
    dynamic card = anchor;
    dynamic parent = anchor.parent;
    for (int depth = 0; depth < 6 && parent != null; depth++) {
      final Set<String> ids = submissionIdsIn(parent);
      if (ids.length != 1 || !ids.contains(id)) break;
      card = parent;
      parent = parent.parent;
    }
    String? thumb = elementMediaUrl(anchor);
    String? title;
    for (final element in card.querySelectorAll('video[poster]')) {
      thumb ??= soFurryMediaUrl(element.attributes['poster']);
    }
    for (final element in card.querySelectorAll(
      'img, picture source, [style*="background"]',
    )) {
      thumb ??= elementMediaUrl(element);
      final String? alt = element.attributes['alt']?.trim();
      if (title == null && alt != null && alt.isNotEmpty) title = alt;
      if (thumb != null && title != null) break;
    }
    String cleanText(String? value) =>
        (value ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    title ??= cleanText(anchor.attributes['title']).isEmpty
        ? null
        : cleanText(anchor.attributes['title']);
    title ??= cleanText(anchor.attributes['aria-label']).isEmpty
        ? null
        : cleanText(anchor.attributes['aria-label']);
    title ??=
        cleanText(
          card
              .querySelector(
                'h1, h2, h3, h4, [class*="title"], [class*="name"], strong',
              )
              ?.text,
        ).isEmpty
        ? null
        : cleanText(
            card
                .querySelector(
                  'h1, h2, h3, h4, [class*="title"], [class*="name"], strong',
                )
                ?.text,
          );
    if (title == null) {
      final String anchorText = cleanText(anchor.text);
      if (anchorText.isNotEmpty && anchorText.length <= 180) {
        title = anchorText;
      }
    }
    // Author: profile link inside the card wins; its handle is
    // the /u/<handle> segment, its text the display name.
    String? authorHandle;
    String? authorName;
    for (final link in card.querySelectorAll('a[href]')) {
      final String href = link.attributes['href'] ?? '';
      final RegExpMatch? userMatch = RegExp(
        r'/u/([A-Za-z0-9_.-]+)',
      ).firstMatch(href);
      if (userMatch == null) continue;
      authorHandle = userMatch.group(1);
      final String text = cleanText(link.text);
      if (text.isNotEmpty && text.length <= 80) authorName = text;
      break;
    }
    final String cardText = cleanText(card.text);
    if (authorName == null) {
      final String? byName = RegExp(
        r'\bby\s+([A-Za-z0-9_.-]{2,40})\b',
        caseSensitive: false,
      ).firstMatch(cardText)?.group(1);
      // "Into the Field by the ..." parsed the author as
      // "the" (phone evidence 2026-12-09): stopwords are
      // never handles.
      if (byName != null &&
          !const {
            'the',
            'a',
            'an',
            'and',
            'by',
            'on',
            'in',
            'of',
          }.contains(byName.toLowerCase())) {
        authorName = byName;
        authorHandle ??= authorName;
      }
    }
    final int? ratingValue =
        RegExp(r'\badult\b', caseSensitive: false).hasMatch(cardText)
        ? 20
        : RegExp(r'\bmature\b', caseSensitive: false).hasMatch(cardText)
        ? 10
        : RegExp(
            r'\b(clean|general)\b',
            caseSensitive: false,
          ).hasMatch(cardText)
        ? 0
        : null;
    // Only explicit kind markers count. Descendant classes,
    // titles and hrefs are chrome: utility classes such as
    // `text-sm` and a normal image post's description marked
    // it writing/txt with a Read button (phone evidence
    // 2026-12-09, sofurry.com/s/nrXVYwje).
    final String hints = [
      card.attributes['class'] ?? '',
      card.attributes['data-type'] ?? '',
      card.attributes['data-category'] ?? '',
      card.attributes['aria-label'] ?? '',
      anchor.attributes['class'] ?? '',
      anchor.attributes['data-type'] ?? '',
      anchor.attributes['data-category'] ?? '',
      anchor.attributes['aria-label'] ?? '',
      for (final element in card.querySelectorAll('*')) ...[
        element.attributes['data-type'] ?? '',
        element.attributes['data-category'] ?? '',
        element.attributes['aria-label'] ?? '',
      ],
    ].join(' ').toLowerCase();
    final String? type =
        RegExp(r'\b(story|stories|book|books|writing|poetry)\b').hasMatch(hints)
        ? 'Writing'
        : RegExp(r'\b(music|audio|song)\b').hasMatch(hints)
        ? 'Music'
        : RegExp(r'\b(video|animation|play)\b').hasMatch(hints) ||
              card.querySelector('video') != null
        ? 'Video'
        : RegExp(r'\b(threedee|3d|flash|game|games|web)\b').hasMatch(hints)
        ? 'Web'
        : null;
    String? servedDateAttr() {
      for (final element in [card, ...card.querySelectorAll('*')]) {
        for (final String attr in const [
          'datetime',
          'data-date',
          'data-created-at',
          'data-published-at',
          'data-timestamp',
          'title',
        ]) {
          final String? value = element.attributes[attr];
          if (value != null && parseServedDate(value) != null) return value;
        }
      }
      return card.querySelector('time')?.text;
    }

    final DateTime? cardDate =
        parseServedDate(servedDateAttr()) ?? parseServedDate(cardText);
    final Post? post = soFurryPostFromItem({
      'id': id,
      if (cardDate != null) 'publishedAt': cardDate.toIso8601String(),
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (thumb != null) 'thumbUrl': thumb,
      if (type != null) 'type': type,
      if (authorHandle != null || authorName != null)
        'author': {
          if (authorHandle != null) 'handle': authorHandle,
          if (authorName != null) 'username': authorName,
        },
      if (ratingValue != null) 'rating': ratingValue,
    });
    if (post != null) posts.add(post);
  }
  final bool hasNextLink = document.querySelectorAll('a[href]').any((anchor) {
    final String rel = (anchor.attributes['rel'] ?? '').toLowerCase();
    final String label = (anchor.attributes['aria-label'] ?? '').toLowerCase();
    return rel.split(RegExp(r'\s+')).contains('next') ||
        label == 'next' ||
        label == 'next page';
  });
  return (
    posts: posts,
    hasNextPage: hasNextLink || posts.length >= 24,
    foundList: posts.isNotEmpty,
  );
}

/// Whether [post] is a list partial (detail not fetched yet):
/// list posts carry no folder pools, detail posts always do.
bool isSoFurryPartialPost(Post post) => post.pools == null;

/// Author handle from any payload shape: author.handle,
/// author.username, user/profile objects, authorHandle, or a
/// /u/<handle> profile URL. Browse items omitted author.handle
/// (phone evidence), leaving posts authorless.
String? soFurryAuthorHandle(Map<String, dynamic> item) {
  String? fromMap(Map<String, dynamic> map) {
    for (final String key in const ['handle', 'username', 'userName', 'name']) {
      final String? value = _string(map[key]);
      if (value != null && !value.contains(' ')) return value;
    }
    for (final String key in const [
      'url',
      'profileUrl',
      'profile_url',
      'link',
    ]) {
      final String? value = _string(map[key]);
      if (value != null) {
        final SoFurryLink? link = parseSoFurryLink(
          value.startsWith('http') ? value : '$soFurryBaseUrl$value',
        );
        if (link?.handle != null) return link!.handle;
      }
    }
    return null;
  }

  for (final String key in const [
    'author',
    'user',
    'profile',
    'creator',
    'owner',
  ]) {
    final Object? value = item[key];
    if (value is Map) {
      final String? handle = fromMap(_map(value));
      if (handle != null) return handle;
    } else if (value is String &&
        value.trim().isNotEmpty &&
        !value.contains(' ')) {
      return value.trim();
    }
  }
  for (final String key in const [
    'authorHandle',
    'authorUsername',
    'handle',
    'username',
  ]) {
    final String? value = _string(item[key]);
    if (value != null && !value.contains(' ')) return value;
  }
  for (final String key in const ['authorUrl', 'profileUrl', 'author_url']) {
    final String? value = _string(item[key]);
    if (value != null) {
      final SoFurryLink? link = parseSoFurryLink(
        value.startsWith('http') ? value : '$soFurryBaseUrl$value',
      );
      if (link?.handle != null) return link!.handle;
    }
  }
  return null;
}

/// One parsed list item, or `null` when it cannot be parsed.
/// The title rides in `description` until the detail fills in
/// the body (the model has no title field).
/// Folder pools a submission payload belongs to (the
/// `folders [{id, name, prev, next}]` field), shared by the
/// detail parser and list rows so a pool detected in either
/// surface is the same pool everywhere. [coverFallback] is
/// the row/detail thumbnail, used when the folder itself
/// serves no cover.
List<SoFurryFolderPool> soFurryFolderPoolsFromSubmission(
  Map<String, dynamic> submission, {
  required String? handle,
  String? coverFallback,
}) {
  if (handle == null) return const [];
  return [
    for (final Object? item in _list(submission['folders']))
      if (_map(item)['id'] != null)
        SoFurryFolderPool(
          id: _map(item)['id'].toString(),
          username: handle,
          title:
              _string(_map(item)['name']) ??
              _string(_map(item)['title']) ??
              'SoFurry folder',
          url: soFurryFolderUrl(handle, _map(item)['id'].toString()),
          count: _intOrNull(
            _map(item)['count'] ??
                _map(item)['submissionCount'] ??
                _map(item)['size'],
          ),
          cover:
              _firstMediaUrl(_map(item), _coverKeys) ??
              _firstMediaUrl(_map(item), _thumbKeys) ??
              coverFallback,
          description: _htmlToText(_string(_map(item)['description'])),
        ),
  ];
}

Post? soFurryPostFromItem(Map<String, dynamic> item) {
  try {
    final String? submissionId = item['id']?.toString().trim();
    if (submissionId == null || submissionId.isEmpty) return null;
    final Map<String, dynamic> author = _map(item['author']);
    final String? handle = soFurryAuthorHandle(item);
    final String? authorDisplay =
        _string(author['username']) ??
        _string(author['displayName']) ??
        _string(author['name']) ??
        _string(item['authorName']) ??
        _string(item['author_name']);
    final List<Object?> content = _list(item['content']);
    final Map<String, dynamic> first = content.isEmpty
        ? const {}
        : _map(content.first);
    final String? display =
        _firstMediaUrl(first, _displayKeys) ??
        _firstMediaUrl(item, _displayKeys);
    final String? cover = _firstMediaUrl(item, _coverKeys);
    final String displayExt = _extensionOf(
      display,
      _string(first['extension']) ?? '',
    ).toLowerCase();
    final bool music =
        soFurryIsMusic(_soFurryTypeValue(item), _soFurryCategoryValue(item)) ||
        _soFurryAudioExts.contains(displayExt);
    // Explicit writing evidence beats a JPG cover file with
    // dimensions; a GIF file stays a GIF, never writing.
    final bool writing =
        displayExt != 'gif' && _soFurryWritingEvidence(item, first);
    final bool realImage = !writing && _soFurryRealImageFile(first, displayExt);
    final bool video =
        soFurryIsVideo(_soFurryTypeValue(item), _soFurryCategoryValue(item)) ||
        _soFurryVideoExts.contains(displayExt);
    final bool web =
        !writing &&
        !music &&
        !video &&
        (soFurryIsWeb(_soFurryTypeValue(item), _soFurryCategoryValue(item)) ||
            _soFurryWebExts.contains(displayExt));
    // Media cover chain: thumbnail/cover, else author's
    // avatar; tile falls back to source icon. Sample/preview
    // stay image-only so detail cannot replace the grid
    // thumbnail with an MP4/MP3 (phone evidence 2026-12-09).
    final String? thumb =
        soFurryImagePreview(_firstMediaUrl(item, _thumbKeys)) ??
        soFurryImagePreview(cover) ??
        soFurryImagePreview(display) ??
        ((music || video || writing || web)
            ? _firstMediaUrl(author, _avatarKeys)
            : null);
    final Map<String, dynamic> meta = _map(first['meta']);
    registerSoFurryPostRef(SoFurryPostRef(submissionId: submissionId));
    // A likes/gallery row that carries its folders detects
    // the pool right there, without opening the detail.
    registerSoFurryFoldersForPost(
      soFurryPostId(submissionId),
      soFurryFolderPoolsFromSubmission(
        item,
        handle: handle,
        coverFallback: thumb,
      ),
    );
    _registerSoFurryAvatar(handle, author);
    _registerSoFurryAvatar(handle, {
      'avatarUrl': item['authorAvatar'] ?? item['author_avatar'],
    });
    return Post(
      id: soFurryPostId(submissionId),
      // A music/video list item whose only served URL is its
      // JPG cover has no playable file yet: never hand the
      // cover to the player (black detail, phone evidence
      // 2026-12-09). The detail fetch fills the real file.
      file: music
          ? (_soFurryAudioExts.contains(displayExt) ? display : null)
          : video
          ? (_soFurryVideoExts.contains(displayExt) ? display : null)
          : display ?? cover ?? thumb,
      // A real image uses its full file as sample, never the
      // writing thumbnail/cover chain.
      sample: realImage
          ? soFurryImagePreview(display) ?? thumb
          : soFurryImagePreview(cover) ?? thumb,
      preview: thumb,
      width:
          _intOrNull(meta['width']) ??
          _intOrNull(first['width']) ??
          _intOrNull(item['width']) ??
          400,
      height:
          _intOrNull(meta['height']) ??
          _intOrNull(first['height']) ??
          _intOrNull(item['height']) ??
          400,
      ext: writing
          ? 'txt'
          : video && !_soFurryVideoExts.contains(displayExt)
          ? 'mp4'
          : music && !_soFurryAudioExts.contains(displayExt)
          ? 'mp3'
          : web && !_soFurryWebExts.contains(displayExt)
          ? 'html'
          : _extensionOf(
              display ?? cover ?? thumb,
              _string(first['extension']) ?? 'png',
            ),
      size: _stat(item, const ['size', 'fileSize', 'bytes']),
      variants: null,
      tags: {
        'general': _tags(item['tags']),
        if (handle != null) 'artist': [handle],
      },
      uploaderId: handle == null ? 0 : soFurryUserId(handle),
      uploaderName: handle ?? authorDisplay,
      createdAt: _soFurryDate(item),
      updatedAt: null,
      score: _stat(item, const ['views', 'viewCount', 'score']),
      vote: null,
      isDeleted: false,
      rating: _rating(item['rating']),
      favCount: _stat(item, const [
        'likes',
        'likeCount',
        'favorites',
        'favCount',
      ]),
      isFavorited: _boolStat(item, const [
        'liked',
        'isLiked',
        'favorited',
        'isFavorited',
        'viewerLiked',
      ]),
      commentCount: _stat(item, const ['comments', 'commentCount']),
      description:
          _string(item['title']) ??
          _string(item['name']) ??
          _string(item['headline']) ??
          _string(item['subject']) ??
          _string(first['title']) ??
          '',
      sources: [
        soFurryPostUrl(submissionId),
        if (handle != null) soFurryUserUrl(handle),
      ],
      // Null pools mark the list partial (see isSoFurryPartialPost).
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable SoFurry item', {'error': e});
    return null;
  }
}

/// Every post of one submission detail: the parent plus one
/// child per extra content file, merged onto the cached
/// [listPost] when given (its thumbnail survives).
///
/// Throws [SoFurryException] when the payload carries no
/// submission (deleted, Adult/private hidden from this reader,
/// or a block page).
/// Viewer like state from a detail payload, or null when
/// the payload carries no like-state field (guest reads).
bool? soFurryLikedState(Object? payload, {String? submissionId}) {
  final Map<String, dynamic>? submission = soFurrySubmissionFromPayload(
    payload,
    submissionId: submissionId,
  );
  if (submission == null) return null;
  for (final String key in const [
    'liked',
    'isLiked',
    'likedByMe',
    'isLikedByViewer',
    'favorited',
    'isFavorited',
    'favourited',
    'isFavourited',
    'viewerLiked',
    'viewerHasLiked',
    'hasLiked',
    'viewerFavorited',
    'viewerHasFavorited',
  ]) {
    final Object? value = submission[key];
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final String v = value.trim().toLowerCase();
      if (v == 'true' || v == '1') return true;
      if (v == 'false' || v == '0') return false;
    }
  }
  return null;
}

List<Post> soFurryPostsFromDetail(
  Object? payload, {
  String? submissionId,
  Post? listPost,
  bool signedIn = false,
}) {
  final Map<String, dynamic>? submission = soFurrySubmissionFromPayload(
    payload,
    submissionId: submissionId,
  );
  if (submission == null) {
    throw SoFurryException(
      signedIn
          ? 'That SoFurry submission is unavailable (deleted, '
                'private, or Adult content this account cannot '
                'see). Your Personal Access Token was sent; '
                'check the submission on SoFurry.'
          : 'That SoFurry submission is unavailable (deleted, '
                'private, or Adult content hidden from guests). '
                'Sign in with a Personal Access Token and check '
                'the submission on SoFurry.',
    );
  }
  final String id = submission['id']?.toString().trim() ?? submissionId ?? '';
  if (id.isEmpty) {
    throw SoFurryException(
      signedIn
          ? 'That SoFurry submission is unavailable (deleted, '
                'private, or Adult content this account cannot '
                'see).'
          : 'That SoFurry submission is unavailable (deleted, '
                'private, or Adult content hidden from guests).',
    );
  }
  final Map<String, dynamic> author = _map(submission['author']);
  final String? handle =
      soFurryAuthorHandle(submission) ?? listPost?.uploaderName;
  _registerSoFurryAvatar(handle, author);
  final bool writing = _soFurryWritingEvidence(submission);
  final bool music = soFurryIsMusic(
    _soFurryTypeValue(submission),
    _soFurryCategoryValue(submission),
  );
  final bool video = soFurryIsVideo(
    _soFurryTypeValue(submission),
    _soFurryCategoryValue(submission),
  );
  final bool web =
      !writing &&
      !music &&
      !video &&
      soFurryIsWeb(
        _soFurryTypeValue(submission),
        _soFurryCategoryValue(submission),
      );
  final String title = _string(submission['title']) ?? '';
  final String body = _htmlToText(_string(submission['description']));
  final List<Object?> content = _list(submission['content']);
  final List<Map<String, dynamic>> files = [
    for (final Object? item in content) _map(item),
  ];
  final List<SoFurryFolderPool> folderPools = soFurryFolderPoolsFromSubmission(
    submission,
    handle: handle,
  );

  String writingText(Map<String, dynamic> file) {
    for (final String key in const ['text', 'body', 'content', 'html']) {
      final String? value = _string(file[key]);
      if (value != null) return _htmlToText(value);
    }
    return '';
  }

  final List<Post> posts = [];
  final int fileCount = files.isEmpty ? 1 : files.length;
  final List<int> childIds = [
    for (int i = 1; i < fileCount; i++) soFurryChildPostId(id, i),
  ];
  for (int index = 0; index < fileCount; index++) {
    final Map<String, dynamic> file = files.isEmpty ? const {} : files[index];
    final Map<String, dynamic> meta = _map(file['meta']);
    final String? display = _firstMediaUrl(file, _displayKeys);
    final String displayExt = _extensionOf(
      display,
      _string(file['extension']) ?? '',
    ).toLowerCase();
    final bool fileWriting =
        displayExt != 'gif' &&
        (writing || _soFurryWritingEvidence(submission, file));
    final bool realImage =
        !fileWriting && _soFurryRealImageFile(file, displayExt);
    final bool fileVideo = video || _soFurryVideoExts.contains(displayExt);
    final bool fileMusic = music || _soFurryAudioExts.contains(displayExt);
    final bool fileWeb =
        !fileWriting &&
        !fileMusic &&
        !fileVideo &&
        (web || _soFurryWebExts.contains(displayExt));
    // A detail payload that lost its type must not downgrade
    // a list-classified reading/music/video/web post to its
    // JPG cover (phone evidence 2026-12-09).
    final String listExt = listPost?.ext.toLowerCase() ?? '';
    // An explicit detail type/category, or a real image file,
    // beats a stale list txt: a normal image post with a
    // description must not stay writing (2026-12-09).
    final bool detailKindKnown =
        _soFurryTypeValue(submission) != null ||
        _soFurryCategoryValue(submission) != null ||
        _soFurryExplicitNonWriting(submission);
    final bool listWriting = listExt == 'txt' && !detailKindKnown && !realImage;
    final bool listMusic =
        _soFurryAudioExts.contains(listExt) && !detailKindKnown;
    final bool listVideo =
        _soFurryVideoExts.contains(listExt) && !detailKindKnown;
    final bool listWeb = _soFurryWebExts.contains(listExt) && !detailKindKnown;
    final bool effectiveWriting = fileWriting || listWriting;
    final String? cover = _firstMediaUrl(submission, _coverKeys);
    final bool nonImage =
        effectiveWriting ||
        fileMusic ||
        fileVideo ||
        fileWeb ||
        listMusic ||
        listVideo ||
        listWeb;
    // Non-image kinds keep the list thumbnail first: the
    // detail cover is often only the author avatar, and
    // replacing the grid thumbnail with it (or with nothing)
    // is the reported black/icon-only detail.
    final String? thumb = nonImage
        ? soFurryImagePreview(listPost?.preview) ??
              soFurryImagePreview(listPost?.sample) ??
              soFurryImagePreview(_firstMediaUrl(submission, _thumbKeys)) ??
              soFurryImagePreview(cover) ??
              _firstMediaUrl(author, _avatarKeys)
        : soFurryImagePreview(_firstMediaUrl(submission, _thumbKeys)) ??
              soFurryImagePreview(cover) ??
              soFurryImagePreview(listPost?.preview) ??
              soFurryImagePreview(listPost?.sample);
    final String text = effectiveWriting ? writingText(file) : '';
    final int? wordCount = _intOrNull(meta['wordCount']);
    final String fileTitle = _string(file['title']) ?? '';
    final String writingNote =
        'Writing submission on SoFurry'
        '${wordCount == null ? '' : ' ($wordCount words)'}'
        ' — the full text opens from the source link.';
    final List<String> descriptionParts = [
      if (title.isNotEmpty) title,
      if (fileTitle.isNotEmpty && fileTitle != title) fileTitle,
      if (body.isNotEmpty && body != title) body,
      if (text.isNotEmpty) text,
      if (effectiveWriting && text.isEmpty) writingNote,
    ];
    final int postId = registerSoFurryPostRef(
      SoFurryPostRef(submissionId: id, contentIndex: index),
    );
    if (folderPools.isNotEmpty) {
      registerSoFurryFoldersForPost(postId, folderPools);
    }
    posts.add(
      Post(
        id: index == 0 ? soFurryPostId(id) : soFurryChildPostId(id, index),
        // Playable file only for music/video: a JPG cover is
        // never the file, and the list file survives a detail
        // payload that serves only the cover.
        // A real image detail uses its full file, never the
        // writing thumbnail the list partial carried.
        file: realImage
            ? display
            : (fileMusic || fileVideo || listMusic || listVideo) &&
                  _soFurryImageExts.contains(displayExt)
            ? listPost?.file
            : display ?? cover ?? thumb ?? listPost?.file,
        sample: realImage
            ? soFurryImagePreview(display) ?? thumb
            : nonImage
            ? thumb ??
                  soFurryImagePreview(listPost?.sample) ??
                  soFurryImagePreview(listPost?.preview) ??
                  soFurryImagePreview(cover)
            : soFurryImagePreview(cover) ??
                  thumb ??
                  soFurryImagePreview(listPost?.sample) ??
                  soFurryImagePreview(listPost?.preview),
        preview: thumb ?? soFurryImagePreview(display),
        width:
            _intOrNull(meta['width']) ??
            _intOrNull(file['width']) ??
            _intOrNull(submission['width']) ??
            (listPost != null && listPost.width != 400
                ? listPost.width
                : null) ??
            400,
        height:
            _intOrNull(meta['height']) ??
            _intOrNull(file['height']) ??
            _intOrNull(submission['height']) ??
            (listPost != null && listPost.height != 400
                ? listPost.height
                : null) ??
            400,
        ext: effectiveWriting
            ? 'txt'
            : (fileVideo || listVideo) &&
                  !_soFurryVideoExts.contains(displayExt)
            ? (listVideo ? listPost!.ext : 'mp4')
            : (fileMusic || listMusic) &&
                  !_soFurryAudioExts.contains(displayExt)
            ? (listMusic ? listPost!.ext : 'mp3')
            : (fileWeb || listWeb) && !_soFurryWebExts.contains(displayExt)
            ? (listWeb ? listPost!.ext : 'html')
            : _extensionOf(
                display ?? cover,
                _string(file['extension']) ?? listPost?.ext ?? 'png',
              ),
        size: _stat(submission, const ['size', 'fileSize', 'bytes']) != 0
            ? _stat(submission, const ['size', 'fileSize', 'bytes'])
            : (listPost?.size ?? 0),
        variants: null,
        tags: {
          'general': {
            ..._tags(submission['tags']),
            ...(listPost?.tags['general'] ?? const <String>[]),
          }.toList(),
          if (handle != null) 'artist': [handle],
        },
        uploaderId: handle == null ? 0 : soFurryUserId(handle),
        uploaderName: handle,
        createdAt: _dateOrFallback(
          _soFurryDate(submission),
          listPost?.createdAt,
        ),
        updatedAt: null,
        score: _stat(submission, const ['views', 'viewCount', 'score']) != 0
            ? _stat(submission, const ['views', 'viewCount', 'score'])
            : (listPost?.score ?? 0),
        vote: null,
        isDeleted: false,
        rating: submission['rating'] == null && listPost != null
            ? listPost.rating
            : _rating(submission['rating']),
        favCount:
            _stat(submission, const [
                  'likes',
                  'likeCount',
                  'favorites',
                  'favCount',
                ]) !=
                0
            ? _stat(submission, const [
                'likes',
                'likeCount',
                'favorites',
                'favCount',
              ])
            : (listPost?.favCount ?? 0),
        isFavorited:
            _boolStat(submission, const [
              'liked',
              'isLiked',
              'favorited',
              'isFavorited',
              'viewerLiked',
            ]) ||
            (listPost?.isFavorited ?? false),
        commentCount: _stat(submission, const ['comments', 'commentCount']) != 0
            ? _stat(submission, const ['comments', 'commentCount'])
            : (listPost?.commentCount ?? 0),
        description: descriptionParts.join('\n\n'),
        sources: [
          soFurryPostUrl(id),
          if (handle != null) soFurryUserUrl(handle),
        ],
        pools: const [],
        relationships: Relationships(
          parentId: index == 0 ? null : soFurryPostId(id),
          hasChildren: index == 0 && childIds.isNotEmpty,
          hasActiveChildren: index == 0 ? childIds.isNotEmpty : null,
          children: index == 0 ? childIds : const [],
        ),
      ),
    );
  }
  return posts;
}

/// A minimal SoFurry user from a profile payload, or `null`
/// when no profile object is found.
User? soFurryUserFromPayload(Object? payload, {required String handle}) {
  Map<String, dynamic>? found;
  void visit(Object? value, int depth) {
    if (found != null || depth > 10) return;
    if (value is Map) {
      final Map<String, dynamic> map = _map(value);
      final String? mapHandle = _string(map['handle']);
      if (mapHandle != null &&
          mapHandle.toLowerCase() == handle.toLowerCase() &&
          (map.containsKey('avatarUrl') ||
              map.containsKey('username') ||
              map.containsKey('headerUrl'))) {
        found = map;
        return;
      }
      for (final Object? item in map.values) {
        visit(item, depth + 1);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        visit(item, depth + 1);
      }
    }
  }

  visit(soFurryUnpack(payload), 0);
  final Map<String, dynamic>? profile = found;
  if (profile == null) return null;
  return User(
    id: soFurryUserId(handle),
    name: handle,
    avatarId: null,
    avatarUrl: _firstMediaUrl(profile, _avatarKeys),
    about: UserAbout(
      bio: _htmlToText(_string(profile['bio'] ?? profile['description'])),
      comission: profile['commissionsOpen'] == true ? 'open' : null,
    ),
    stats: UserStats(
      createdAt: null,
      levelString: _string(profile['username']),
      favoriteCount: _intOrNull(profile['likes'] ?? profile['likeCount']),
      postUpdateCount: null,
      postUploadCount: _intOrNull(
        profile['submissions'] ?? profile['submissionCount'],
      ),
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

/// One JSON GET against sofurry.com, with readable errors.
/// Guest-first by default, retrying once with the PAT/OAuth
/// Bearer when refused (401/403/404 — Adult/private hiding);
/// with [preferSession] the Bearer goes first and a refusal
/// retries as guest. Whether the Bearer unlocks the content
/// is SoFurry's call, never promised.
Future<Object?> soFurryJsonGet(
  Dio dio,
  String url, {
  Map<String, dynamic>? queryParameters,
  SoFurrySession? session,
  String? websiteCookie,
  CancelToken? cancelToken,
  bool preferSession = false,
  Duration? timeout,
}) async {
  // Empty handle would 400: never send it.
  final Object? handleParam = queryParameters?['handle'];
  if (handleParam != null && handleParam.toString().trim().isEmpty) {
    throw const SoFurryException(
      'That SoFurry user has no handle to load. Open the author '
      'from a submission or search user:<handle>.',
    );
  }
  final Uri uri = Uri.parse(url);
  final auth = soFurryAuthForUri(uri);
  Future<Object?> attempt({String? bearerToken, String? cookie}) async {
    final Response response = await dio.get(
      url,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: Options(
        headers: {
          'Accept': '*/*',
          'Referer': '$soFurryBaseUrl/browse',
          // Matrix: Bearer only api.sofurry.com, cookie only
          // sofurry/www, never both.
          if (bearerToken != null && auth.bearer)
            'Authorization': 'Bearer $bearerToken',
          if (cookie != null && cookie.isNotEmpty && auth.cookie)
            'Cookie': cookie,
        },
        validateStatus: (status) => status != null && status < 500,
        // Detail reads pass a short timeout: the sequential
        // .data -> guest -> HTML fallback chain must finish
        // (detail or readable error) instead of holding the
        // skeleton through several 20s stalls.
        connectTimeout: timeout,
        sendTimeout: timeout,
        receiveTimeout: timeout,
      ),
    );
    final int status = response.statusCode ?? 200;
    if (status >= 400) {
      throw _soFurryStatusError(
        status,
        signedIn: bearerToken != null || cookie != null,
      );
    }
    return response.data;
  }

  final String? bearer = auth.bearer ? session?.bearerToken : null;
  final String? cookie = auth.cookie ? websiteCookie : null;
  final bool hasCredential =
      bearer != null || (cookie != null && cookie.isNotEmpty);
  try {
    return await attempt(
      bearerToken: preferSession ? bearer : null,
      cookie: preferSession ? cookie : null,
    );
  } on SoFurryException catch (e) {
    if ((preferSession || hasCredential) &&
        (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404)) {
      // One sequential fallback, still never both credentials.
      return attempt(
        bearerToken: preferSession ? null : bearer,
        cookie: preferSession ? null : cookie,
      );
    }
    rethrow;
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status != null) {
      throw _soFurryStatusError(status, signedIn: hasCredential);
    }
    throw SoFurryException(
      'Could not reach SoFurry: ${e.message ?? e.type.name}. '
      '$soFurryUnavailableHelp',
    );
  }
}

SoFurryException _soFurryStatusError(int status, {bool signedIn = false}) =>
    switch (status) {
      404 => SoFurryException(
        signedIn
            ? 'SoFurry could not find that submission or user '
                  '(404). Adult and private content may be '
                  'hidden from this account.'
            : 'SoFurry could not find that submission or user '
                  '(404). Adult and private content is hidden '
                  'from guests.',
        statusCode: 404,
      ),
      401 || 403 => SoFurryException(
        signedIn
            ? 'SoFurry refused this request (HTTP $status) even '
                  'with your Personal Access Token. Check the '
                  'token in Edit account and try again.'
            : 'SoFurry refused this guest request (HTTP $status). '
                  'Adult content needs a signed-in account on '
                  'SoFurry; sign in with a Personal Access Token '
                  'and try again.',
        statusCode: status,
      ),
      429 => const SoFurryException(
        'SoFurry rate-limited the request (HTTP 429). '
        'Wait a bit and try again.',
        statusCode: 429,
      ),
      _ => SoFurryException(
        'SoFurry answered with HTTP $status. $soFurryUnavailableHelp',
        statusCode: status,
      ),
    };

/// One global browse/search page: empty [text] is the home
/// grid, otherwise plain-word text search. The site's JSON
/// browse/search routes are tried in order (`/api/browse`,
/// `/browse.data`, `/api/search`, `/search.data`,
/// `/api/submissions` — the `/api/…` resource-route pattern of
/// `/api/profile` and the Remix `.data` pattern of
/// `/s/<id>.data`); the first route answering with a
/// submission list wins. Signed in, the PAT/OAuth Bearer is
/// sent first so home/search see what the account sees
/// (phone evidence 2026-12-07: with a PAT, author grids
/// loaded but home/search had no route at all). Throws
/// [soFurryBrowseFailedHelp] when no route answers with a
/// list — never a bare failure for an empty query.
/// The ext a server-side browse category proves, even when
/// the card itself only carries a JPG cover: the corner sign
/// must read video/music/book/planet from the first grid,
/// never the image icon (phone evidence 2026-12-09).
String? soFurryCategoryExt(String? category) => switch (category) {
  'video' => 'mp4',
  'music' => 'mp3',
  'writing' => 'txt',
  'threedee' || 'games' => 'html',
  _ => null,
};

bool _soFurryExtMatches(String ext, String categoryExt) =>
    switch (categoryExt) {
      'mp4' => _soFurryVideoExts.contains(ext.toLowerCase()),
      'mp3' => _soFurryAudioExts.contains(ext.toLowerCase()),
      'html' => _soFurryWebExts.contains(ext.toLowerCase()),
      _ => ext == categoryExt,
    };

/// Annotates [posts] read under [category] with the kind the
/// category proves. Shared by browse/Hot and by author/
/// likes/folder reads, where the chip category is applied
/// locally after the profile page answers.
List<Post> soFurryAnnotateCategory(List<Post> posts, String? category) {
  final String? ext = soFurryCategoryExt(category);
  if (ext == null) return posts;
  return [
    for (final Post post in posts)
      // Browse category=writing is server-filtered: a list
      // partial whose only file is a JPG/PNG cover is still a
      // writing (phone evidence 2026-12-10, grid image badge
      // while detail had Read). A completed detail that proved
      // a real image/GIF is never relabeled writing.
      _soFurryExtMatches(post.ext, ext) ||
              (ext == 'txt' &&
                  (post.ext.toLowerCase() == 'gif' ||
                      (_soFurryImageExts.contains(post.ext.toLowerCase()) &&
                          !isSoFurryPartialPost(post))))
          ? post
          : post.copyWith(ext: ext),
  ];
}

({List<Post> posts, bool hasNextPage, bool foundList})
_soFurryAnnotateBrowseCategory(
  ({List<Post> posts, bool hasNextPage, bool foundList}) parsed,
  String? category,
) => (
  posts: soFurryAnnotateCategory(parsed.posts, category),
  hasNextPage: parsed.hasNextPage,
  foundList: parsed.foundList,
);

Future<({List<Post> posts, bool hasNextPage, bool foundList})>
soFurryBrowsePage(
  Dio dio, {
  String text = '',
  int page = 1,
  String sortBy = 'latest',
  String? category,
  SoFurrySession? session,
  String? websiteCookie,
  CancelToken? cancelToken,
}) async {
  final Map<String, dynamic> params = {
    // page=N is real here (1, 2, 3… as the web scrolls);
    // the site serves 100/page and ignores per_page
    // (browse HAR 2026-12-10).
    'page': page,
    // Search is browse + &q=<text> (Dio URL-encodes).
    if (text.isNotEmpty) 'q': text,
    // All/category sections are browse, server-filtered by
    // category and sorted by the site: latest, popularity
    // (Hot), relevance, views or likes (HAR 2026-12-10).
    'sort_by': sortBy,
    if (category != null) 'category': category,
    'max_rating': soFurryMaxRating(nsfwHidden: nsfwHiddenSwitch.value),
  };
  // The scroll request itself is browse.data with the route
  // named; without _routes the first answer defers
  // resultsPromise to a second turbo-stream line.
  const List<String> routes = [
    '/browse.data',
    '/browse',
    '/api/browse',
    '/api/submissions',
    '/api/search',
    '/search.data',
  ];

  // One pass over the routes with one credential choice.
  // §425: an empty list is NOT accepted from the first
  // route that answers it — a stale website session/PAT
  // makes browse answer 200 with an empty submissions
  // list (Home read "No posts" while the same song/profile
  // opened fine through the detail's guest retry). Keep
  // trying the other routes, then the guest pass below;
  // only a search/category/end page may stay empty.
  Future<({List<Post> posts, bool hasNextPage, bool foundList})?> pass({
    required SoFurrySession? passSession,
    required String? passCookie,
    Map<String, dynamic>? passParams,
  }) async {
    final Map<String, dynamic> effectiveParams = passParams ?? params;
    ({List<Post> posts, bool hasNextPage, bool foundList})? empty;
    for (final String route in routes) {
      try {
        final Object? payload = await soFurryJsonGet(
          dio,
          '$soFurryBaseUrl$route',
          queryParameters: route == '/browse.data'
              ? {
                  ...effectiveParams,
                  '_json': '1',
                  '_routes': 'features/browse/routes/browse',
                }
              : effectiveParams,
          session: passSession,
          websiteCookie: passCookie,
          cancelToken: cancelToken,
          preferSession: true,
        );
        final parsed = payload is String
            ? soFurryListPageFromHtml(payload)
            : soFurryListPageFromJson(payload);
        if (!parsed.foundList) continue;
        if (parsed.posts.isNotEmpty) {
          return _soFurryAnnotateBrowseCategory(parsed, category);
        }
        empty ??= _soFurryAnnotateBrowseCategory(parsed, category);
        // An empty continuation page is the honest end.
        if (page > 1) return empty;
      } on SoFurryException {
        // Try the next route; the last failure is reported
        // below as one readable browse/search error.
        continue;
      }
    }
    return empty;
  }

  final bool hasCredential =
      session != null || (websiteCookie != null && websiteCookie.isNotEmpty);
  var result = await pass(passSession: session, passCookie: websiteCookie);
  if ((result == null || result.posts.isEmpty) && page <= 1) {
    // §659 guest desktop: browse with max_rating answered
    // an empty Home. The site's own HAR browse requests omit
    // max_rating (filters ride the account/guest defaults);
    // retry that exact shape. The local NSFW-off filter
    // still hides Adult if the unfiltered page carries it.
    final Map<String, dynamic> siteParams = Map.of(params)
      ..remove('max_rating');
    final site = await pass(
      passSession: session,
      passCookie: websiteCookie,
      passParams: siteParams,
    );
    if (site != null && site.posts.isNotEmpty) return site;
    result ??= site;
  }
  if ((result == null || result.posts.isEmpty) && page <= 1 && hasCredential) {
    // Session-first browse came back empty/unreadable:
    // retry as guest, like the submission detail does.
    final guest = await pass(passSession: null, passCookie: null);
    if (guest != null && guest.posts.isNotEmpty) return guest;
    result ??= guest;
  }
  if (result != null && result.posts.isNotEmpty) return result;
  if (result != null) {
    // Empty is honest for a text search, a category with
    // nothing in it, or a continuation page — never for
    // the global Home, which always has posts. Home empty
    // after every route (and the guest pass) is a session/
    // route failure, said honestly with a Sign in button
    // instead of a bare "No posts".
    if (text.isNotEmpty || category != null || page > 1) return result;
    throw SoFurryException(
      hasCredential
          ? 'SoFurry browse answered with no posts. Your '
                'website session may have expired — sign in '
                'again to reconnect it, then retry.'
          : 'SoFurry guest browse answered with no posts. '
                'Public browsing may need a signed-in account '
                'right now — sign in with a Personal Access '
                'Token or OAuth in Edit account, then retry.',
    );
  }
  throw SoFurryException(
    hasCredential
        ? soFurryBrowseFailedHelp
        : 'SoFurry guest browse did not answer. Public '
              'browsing may need a signed-in account right '
              'now — sign in with a Personal Access Token or '
              'OAuth in Edit account, then retry.',
  );
}

/// Fetches the submission a SoFurry link points at as guest,
/// for the shared References/tag-sync/template paths (the
/// Writing import). Returns `null` when the link is not a
/// SoFurry submission link.
Future<Post?> fetchSoFurryPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final SoFurryLink? parsed = parseSoFurryLink(link);
  if (parsed == null || parsed.kind != 'post' || parsed.submissionId == null) {
    return null;
  }
  final Object? payload = await soFurryJsonGet(
    dio,
    '$soFurryBaseUrl/s/${parsed.submissionId}.data',
    cancelToken: cancelToken,
  );
  return soFurryPostsFromDetail(
    payload,
    submissionId: parsed.submissionId,
  ).first;
}
