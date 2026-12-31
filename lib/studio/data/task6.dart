import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/useful_page.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Task 6 (Okami 2026-12-12, §175): Useful Sites / Resources +
/// Attach File. Useful Pages keeps its table/page and gains tags,
/// a free-form category and list import; Resources is its own
/// catalogue (apps, games, downloads, extensions, mods) and
/// attachments are one shared table keyed by (owner kind, owner
/// id), so references, journals, characters, resources and
/// stories/fanfics all attach files the same way. Schema v39.

/// Splits a tag field: commas, semicolons or newlines separate,
/// a leading `#` is dropped, duplicates (any case) collapse.
List<String> parseTagList(String raw) {
  final List<String> out = [];
  final Set<String> seen = {};
  for (final String part in raw.split(RegExp(r'[,;\n]'))) {
    String tag = part.trim();
    if (tag.startsWith('#')) tag = tag.substring(1).trim();
    if (tag.isEmpty) continue;
    if (seen.add(tag.toLowerCase())) out.add(tag);
  }
  return out;
}

/// Tags as stored: a JSON list. Tolerant on read — a plain
/// comma string (hand-edited / imported rows) also parses.
List<String> decodeTagList(Object? raw) {
  if (raw is List) {
    return parseTagList(raw.map((e) => '$e').join(','));
  }
  if (raw is String && raw.trim().isNotEmpty) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) return decodeTagList(decoded);
    } on FormatException {
      // Not JSON: fall through to the comma form.
    }
    return parseTagList(raw);
  }
  return const [];
}

String encodeTagList(List<String> tags) =>
    jsonEncode(parseTagList(tags.join(',')));

/// Case-insensitive "every word appears somewhere" search over
/// [fields] (title, url, category, tags, description, …).
bool task6Matches(String query, Iterable<String> fields) {
  final List<String> words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return true;
  final String haystack = fields.join(' ').toLowerCase();
  return words.every(haystack.contains);
}

bool parseImportedBool(Object? raw) =>
    raw == true ||
    raw == 1 ||
    const {
      'true',
      'yes',
      'si',
      'sí',
      'nsfw',
      '1',
    }.contains(raw?.toString().trim().toLowerCase());

enum ResourceKind {
  tool('Tool'),
  app('App'),
  game('Game'),
  download('Download'),
  extension('Extension'),
  mod('Mod'),
  other('Other');

  const ResourceKind(this.label);
  final String label;

  static ResourceKind fromName(String? name) {
    final String n = (name ?? '').trim().toLowerCase();
    if (n == 'tools') return ResourceKind.tool;
    return ResourceKind.values.firstWhere(
      (k) => k.name == n || k.label.toLowerCase() == n,
      orElse: () => ResourceKind.other,
    );
  }
}

/// One catalogued resource: an app, game, download page,
/// extension or mod, with the fields that identify it.
@immutable
class StudioResource {
  const StudioResource({
    this.id,
    this.kind = ResourceKind.other,
    required this.title,
    this.url = '',
    this.description = '',
    this.category = '',
    this.tags = const [],
    this.platform = '',
    this.version = '',
    this.author = '',
    this.license = '',
    this.price = '',
    this.imageUrl = '',
    this.nsfw = false,
    this.audience = UsefulAudience.general,
  });

  factory StudioResource.fromRow(Map<String, Object?> r) => StudioResource(
    id: r['id'] as int?,
    kind: ResourceKind.fromName(r['kind'] as String?),
    title: r['title'] as String? ?? '',
    url: r['url'] as String? ?? '',
    description: r['description'] as String? ?? '',
    category: r['category'] as String? ?? '',
    tags: decodeTagList(r['tags']),
    platform: r['platform'] as String? ?? '',
    version: r['version'] as String? ?? '',
    author: r['author'] as String? ?? '',
    license: r['license'] as String? ?? '',
    price: r['price'] as String? ?? '',
    imageUrl: r['image_url'] as String? ?? '',
    nsfw: (r['nsfw'] as num? ?? 0) != 0,
    audience: UsefulAudience.fromName(r['audience'] as String?),
  );

  factory StudioResource.fromJson(Map<String, dynamic> j) {
    final String category = (j['category'] ?? j['section_name'] ?? '')
        .toString()
        .trim();
    ResourceKind kind = ResourceKind.fromName(
      (j['kind'] ?? j['type'])?.toString(),
    );
    // §372: Tools live in Resources.
    if (category.toLowerCase() == 'tools' ||
        (j['section'] ?? '').toString().trim().toLowerCase() == 'tools') {
      kind = ResourceKind.tool;
    }
    return StudioResource(
      kind: kind,
      title: (j['title'] ?? j['name'] ?? '').toString().trim(),
      url: (j['url'] ?? j['link'] ?? j['download_url'] ?? '').toString().trim(),
      description: (j['description'] ?? j['notes'] ?? '').toString().trim(),
      category: category,
      tags: decodeTagList(j['tags']),
      platform: (j['platform'] ?? j['os'] ?? '').toString().trim(),
      version: (j['version'] ?? '').toString().trim(),
      author: (j['author'] ?? j['creator'] ?? j['developer'] ?? '')
          .toString()
          .trim(),
      license: (j['license'] ?? '').toString().trim(),
      price: (j['price'] ?? '').toString().trim(),
      imageUrl: (j['image_url'] ?? j['image'] ?? j['icon'] ?? '')
          .toString()
          .trim(),
      nsfw: parseImportedBool(j['nsfw']),
      audience: UsefulAudience.fromName(j['audience']?.toString()),
    );
  }

  final int? id;
  final ResourceKind kind;
  final String title;
  final String url;
  final String description;
  final String category;
  final List<String> tags;
  final String platform;
  final String version;
  final String author;
  final String license;
  final String price;
  final String imageUrl;
  final bool nsfw;
  final UsefulAudience audience;

  bool matches(String query) => task6Matches(query, [
    title,
    url,
    kind.label,
    category,
    description,
    platform,
    version,
    author,
    license,
    price,
    audience.label,
    ...tags,
  ]);

  /// §601: the icon as an image — a local file, an image
  /// URL or a post link. [imageUrl] keeps the stored form
  /// (bare URL for URL icons, NoteImage JSON otherwise).
  NoteImage? get iconImage => decodeNoteImageField(imageUrl);

  /// §1275 (Okami 2026-12-31 09:17 CST: «En resources las
  /// imagenes de los juegos salen super pequeñas»): a game's
  /// stored image is its cover (seeded §1264 from the
  /// directory page), not a 64px icon — the card paints it
  /// filling the tile. Other kinds keep the §601 chosen
  /// icon / automatic favicon at icon size.
  bool get coverFillsCard1275 =>
      kind == ResourceKind.game && iconImage != null;

  StudioResource copyWith({
    int? id,
    ResourceKind? kind,
    String? title,
    String? url,
    String? description,
    String? category,
    List<String>? tags,
    String? platform,
    String? version,
    String? author,
    String? license,
    String? price,
    String? imageUrl,
    bool? nsfw,
    UsefulAudience? audience,
  }) => StudioResource(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    title: title ?? this.title,
    url: url ?? this.url,
    description: description ?? this.description,
    category: category ?? this.category,
    tags: tags ?? this.tags,
    platform: platform ?? this.platform,
    version: version ?? this.version,
    author: author ?? this.author,
    license: license ?? this.license,
    price: price ?? this.price,
    imageUrl: imageUrl ?? this.imageUrl,
    nsfw: nsfw ?? this.nsfw,
    audience: audience ?? this.audience,
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'title': title,
    'url': url,
    'description': description,
    'category': category,
    'tags': tags,
    'platform': platform,
    'version': version,
    'author': author,
    'license': license,
    'price': price,
    'image_url': imageUrl,
    'nsfw': nsfw,
    'audience': audience.name,
  };
}

/// How an attached file is held: copied into the app's own
/// `studio_attachments` folder (Android, where a picked path may
/// not stay readable), or linked in place (desktop).
enum AttachmentMode {
  copied,
  linked;

  static AttachmentMode fromName(String? name) =>
      name == 'copied' ? AttachmentMode.copied : AttachmentMode.linked;
}

/// Owner kinds an attachment can hang from. `story` covers
/// stories and fanfics alike (one table in the app).
abstract final class AttachmentOwner {
  static const String reference = 'reference';
  static const String journal = 'journal';
  static const String character = 'character';
  static const String resource = 'resource';
  static const String story = 'story';
  static const String task = 'task';
}

@immutable
class StudioAttachment {
  const StudioAttachment({
    this.id,
    required this.ownerKind,
    required this.ownerId,
    required this.name,
    required this.path,
    this.originalPath = '',
    this.mode = AttachmentMode.linked,
    this.sizeBytes = 0,
  });

  factory StudioAttachment.fromRow(Map<String, Object?> r) => StudioAttachment(
    id: r['id'] as int?,
    ownerKind: r['owner_kind'] as String? ?? '',
    ownerId: r['owner_id'] as String? ?? '',
    name: r['name'] as String? ?? '',
    path: r['path'] as String? ?? '',
    originalPath: r['original_path'] as String? ?? '',
    mode: AttachmentMode.fromName(r['mode'] as String?),
    sizeBytes: (r['size_bytes'] as num?)?.toInt() ?? 0,
  );

  final int? id;
  final String ownerKind;
  final String ownerId;
  final String name;

  /// Where the file is opened from: the copy (copied mode) or
  /// the original in place (linked mode).
  final String path;

  /// The file as picked, kept for display/relink context. In
  /// copied mode this is never opened and never deleted.
  final String originalPath;
  final AttachmentMode mode;
  final int sizeBytes;

  bool get exists => path.isNotEmpty && File(path).existsSync();
  String get extension => p.extension(name).replaceFirst('.', '').toLowerCase();
}

/// The shared attach-file rules, kept pure/file-only so tests
/// can prove them without a phone: Android copies (with a
/// warning shown by the UI first), desktop links; removing an
/// attachment only ever deletes the app's own copy inside
/// `attachmentsDir` — never the original, never a linked file.
abstract final class AttachmentFiles {
  static const String folderName = 'studio_attachments';

  static AttachmentMode modeFor({required bool isAndroid}) =>
      isAndroid ? AttachmentMode.copied : AttachmentMode.linked;

  /// A safe, non-colliding file name inside the attachments
  /// folder: `name.ext`, then `name (2).ext`, …
  static String uniqueName(Directory dir, String name) {
    final String safe = p
        .basename(name)
        .replaceAll(RegExp(r'[/\\:*?"<>|]'), '_')
        .trim();
    final String base = safe.isEmpty ? 'attachment' : safe;
    if (!File(p.join(dir.path, base)).existsSync()) return base;
    final String ext = p.extension(base);
    final String stem = ext.isEmpty
        ? base
        : base.substring(0, base.length - ext.length);
    for (int i = 2; ; i++) {
      final String candidate = '$stem ($i)$ext';
      if (!File(p.join(dir.path, candidate)).existsSync()) return candidate;
    }
  }

  /// Copies [source] into [dir] (created if needed) under a
  /// unique name and returns the copy. The source is untouched.
  static Future<File> copyInto(Directory dir, File source, String name) async {
    await dir.create(recursive: true);
    final File dest = File(p.join(dir.path, uniqueName(dir, name)));
    return source.copy(dest.path);
  }

  /// True only for the app's own copy: copied mode AND the path
  /// really inside [attachmentsDir]. Anything else — a linked
  /// original, a copied row whose path points outside — is
  /// never deleted by the app.
  static bool isOwnCopy(StudioAttachment a, Directory attachmentsDir) {
    if (a.mode != AttachmentMode.copied || a.path.isEmpty) return false;
    final String dir = p.normalize(p.absolute(attachmentsDir.path));
    final String path = p.normalize(p.absolute(a.path));
    return p.isWithin(dir, path);
  }

  /// Deletes the app's own copy if (and only if) [isOwnCopy];
  /// returns whether a file was deleted. The original file is
  /// never touched.
  static Future<bool> deleteOwnCopy(
    StudioAttachment a,
    Directory attachmentsDir,
  ) async {
    if (!isOwnCopy(a, attachmentsDir)) return false;
    final File file = File(a.path);
    if (!await file.exists()) return false;
    await file.delete();
    return true;
  }
}

/// Normalizes a pasted/imported URL: adds https:// when the
/// scheme is missing; null when it still is not a web URL.
String? normalizeImportedUrl(String raw) {
  String url = raw.trim();
  if (url.isEmpty) return null;
  if (!url.contains('://')) url = 'https://$url';
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return url;
}

UsefulPage _usefulFromMap(Map<String, dynamic> j) {
  final String url =
      normalizeImportedUrl(
        (j['url'] ?? j['link'] ?? j['href'] ?? '').toString(),
      ) ??
      '';
  final String rawCategory = (j['category'] ?? '').toString().trim();
  final UsefulPageCategory? known = UsefulPageCategory.values
      .where(
        (c) =>
            c.name == rawCategory.toLowerCase() ||
            c.label.toLowerCase() == rawCategory.toLowerCase(),
      )
      .firstOrNull;
  String title = (j['title'] ?? j['name'] ?? '').toString().trim();
  if (title.isEmpty && url.isNotEmpty) {
    title = Uri.tryParse(url)?.host ?? url;
  }
  final UsefulSectionKind sectionKind = UsefulSectionKind.fromName(
    (j['section_kind'] ?? j['section'] ?? j['shelf'])?.toString(),
  );
  final String sectionName = (j['section_name'] ?? j['category_name'] ?? '')
      .toString()
      .trim();
  return UsefulPage(
    title: title,
    url: url,
    category: known ?? UsefulPageCategory.other,
    customCategory: known == null ? rawCategory : '',
    description: (j['description'] ?? j['notes'] ?? '').toString().trim(),
    tags: decodeTagList(j['tags']),
    sectionKind: sectionKind,
    // Category as marked in the list is the editable
    // category/section name; audience names are not categories.
    sectionName: sectionName.isNotEmpty
        ? sectionName
        : known == null
        ? rawCategory
        : '',
    icon: decodeNoteImageField(j['icon'] ?? j['image'] ?? j['image_url']),
    audience: j['audience'] != null
        ? UsefulAudience.fromName(j['audience'].toString())
        : switch (known) {
            UsefulPageCategory.furry => UsefulAudience.furry,
            UsefulPageCategory.brony => UsefulAudience.brony,
            _ => UsefulAudience.general,
          },
    nsfw: parseImportedBool(j['nsfw']),
  );
}

final RegExp _urlInText = RegExp(
  r'https?://[^\s|)\]]+|[^\s|]+\.[a-z]{2,}(?:/[^\s|)\]]*)?',
  caseSensitive: false,
);
final RegExp _markdownLink = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');

/// Parses one text line into a map: markdown `[Title](url)`,
/// `Title | url | category | tags | description`, `Title - url`,
/// or a bare URL (title from its host).
Map<String, dynamic>? _lineToMap(String line) {
  final String trimmed = line.trim();
  if (trimmed.isEmpty || trimmed.startsWith('#')) return null;
  final RegExpMatch? md = _markdownLink.firstMatch(trimmed);
  if (md != null) {
    return {'title': md.group(1), 'url': md.group(2)};
  }
  if (trimmed.contains('|')) {
    final List<String> parts = trimmed.split('|').map((e) => e.trim()).toList();
    // Title | url | … or url | Title | …
    final int urlIndex = parts.indexWhere(
      (part) => normalizeImportedUrl(part) != null && part.contains('.'),
    );
    if (urlIndex < 0) return null;
    final List<String> rest = [...parts]..removeAt(urlIndex);
    return {
      'url': parts[urlIndex],
      if (rest.isNotEmpty) 'title': rest[0],
      if (rest.length > 1) 'category': rest[1],
      if (rest.length > 2) 'tags': rest[2],
      if (rest.length > 3) 'description': rest.sublist(3).join(' | '),
    };
  }
  final RegExpMatch? urlMatch = _urlInText.firstMatch(trimmed);
  if (urlMatch == null) return null;
  final String url = urlMatch.group(0)!;
  String title = trimmed
      .replaceFirst(url, '')
      .replaceAll(RegExp(r'^[\s\-–—:·]+|[\s\-–—:·]+$'), '')
      .trim();
  return {'url': url, if (title.isNotEmpty) 'title': title};
}

/// The maps inside a pasted list: a JSON array, a JSON object
/// holding one (`pages`/`links`/`items`/`resources`/`sites`), a
/// single JSON object, or plain text lines (see [_lineToMap]).
/// Unparseable lines are counted in `skipped`.
({List<Map<String, dynamic>> maps, int skipped}) parseImportMaps(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) return (maps: const [], skipped: 0);
  if (text.startsWith('[') || text.startsWith('{')) {
    try {
      final Object? decoded = jsonDecode(text);
      final List<dynamic> list = switch (decoded) {
        final List<dynamic> l => l,
        final Map<String, dynamic> m =>
          (m['pages'] ??
                  m['links'] ??
                  m['items'] ??
                  m['resources'] ??
                  m['sites'] ??
                  [m])
              as List<dynamic>,
        _ => const [],
      };
      final List<Map<String, dynamic>> maps = [
        for (final Object? e in list)
          if (e is Map)
            e.cast<String, dynamic>()
          // A JSON list of bare URL strings is a list too.
          else if (e is String)
            {'url': e},
      ];
      return (maps: maps, skipped: list.length - maps.length);
    } on FormatException {
      // Not JSON after all: fall through to text lines.
    }
  }
  final List<Map<String, dynamic>> maps = [];
  int skipped = 0;
  for (final String line in text.split('\n')) {
    if (line.trim().isEmpty) continue;
    final Map<String, dynamic>? map = _lineToMap(line);
    if (map == null) {
      skipped++;
    } else {
      maps.add(map);
    }
  }
  return (maps: maps, skipped: skipped);
}

/// A pasted Useful Sites list (JSON or text) as pages ready to
/// insert; entries without a usable URL are skipped.
({List<UsefulPage> pages, int skipped}) parseUsefulPagesImport(String raw) {
  final ({List<Map<String, dynamic>> maps, int skipped}) parsed =
      parseImportMaps(raw);
  final List<UsefulPage> pages = [];
  int skipped = parsed.skipped;
  for (final Map<String, dynamic> map in parsed.maps) {
    final UsefulPage page = _usefulFromMap(map);
    if (page.url.isEmpty || page.title.isEmpty) {
      skipped++;
    } else {
      pages.add(page);
    }
  }
  return (pages: pages, skipped: skipped);
}

/// §372 unified gradual import: one AppFlowy-shaped list can
/// carry Useful Sites, Useful Pages and Resources rows.
/// `section: resources` — or the Tools category, which lives
/// in Resources — routes to Resources; everything else keeps
/// its marked section. No names are invented: categories and
/// sections pass through exactly as marked.
({List<UsefulPage> pages, List<StudioResource> resources, int skipped})
parseUsefulImport(String raw) {
  final ({List<Map<String, dynamic>> maps, int skipped}) parsed =
      parseImportMaps(raw);
  final List<UsefulPage> pages = [];
  final List<StudioResource> resources = [];
  int skipped = parsed.skipped;
  for (final Map<String, dynamic> map in parsed.maps) {
    final UsefulPage page = _usefulFromMap(map);
    final bool toResources =
        page.sectionKind == UsefulSectionKind.resources ||
        page.effectiveCategory.toLowerCase() == 'tools';
    if (toResources) {
      final StudioResource resource = StudioResource.fromJson(map);
      if (resource.title.isEmpty || resource.url.isEmpty) {
        skipped++;
      } else {
        resources.add(
          resource.copyWith(
            url: normalizeImportedUrl(resource.url) ?? resource.url,
          ),
        );
      }
    } else if (page.url.isEmpty || page.title.isEmpty) {
      skipped++;
    } else {
      pages.add(page);
    }
  }
  return (pages: pages, resources: resources, skipped: skipped);
}

/// A pasted Resources list (JSON or text); a resource needs at
/// least a title — the URL may be empty (a local mod, say).
({List<StudioResource> resources, int skipped}) parseResourcesImport(
  String raw,
) {
  final ({List<Map<String, dynamic>> maps, int skipped}) parsed =
      parseImportMaps(raw);
  final List<StudioResource> resources = [];
  int skipped = parsed.skipped;
  for (final Map<String, dynamic> map in parsed.maps) {
    StudioResource resource = StudioResource.fromJson(map);
    final String? url = normalizeImportedUrl(resource.url);
    if (resource.title.isEmpty && url != null) {
      resource = resource.copyWith(title: Uri.tryParse(url)?.host ?? url);
    }
    if (resource.title.isEmpty) {
      skipped++;
    } else {
      resources.add(resource.copyWith(url: url ?? ''));
    }
  }
  return (resources: resources, skipped: skipped);
}

/// Resources + attachments storage (schema v39, raw SQL like the
/// other studio tables), plus the Useful Pages list import.
class Task6Repository {
  Task6Repository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  // --- Resources -------------------------------------------------

  Future<List<StudioResource>> allResources() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_resources_table '
          'ORDER BY title COLLATE NOCASE ASC, id ASC',
        )
        .get();
    return rows.map((r) => StudioResource.fromRow(r.data)).toList();
  }

  Future<int> saveResource(StudioResource r, {bool notify = true}) async {
    final String now = DateTime.now().toIso8601String();
    final List<Object?> values = [
      r.kind.name,
      r.title,
      r.url,
      r.description,
      r.category,
      encodeTagList(r.tags),
      r.platform,
      r.version,
      r.author,
      r.license,
      r.price,
      r.imageUrl,
      if (r.nsfw) 1 else 0,
      r.audience.name,
    ];
    if (r.id == null) {
      await database.customStatement(
        'INSERT INTO studio_resources_table (kind, title, url, '
        'description, category, tags, platform, version, author, '
        'license, price, image_url, nsfw, audience, created_at, '
        'updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [...values, now, now],
      );
      final QueryRow row = await database
          .customSelect('SELECT last_insert_rowid() AS id')
          .getSingle();
      if (notify) version.value++;
      return row.read<int>('id');
    }
    await database.customStatement(
      'UPDATE studio_resources_table SET kind = ?, title = ?, '
      'url = ?, description = ?, category = ?, tags = ?, '
      'platform = ?, version = ?, author = ?, license = ?, '
      'price = ?, image_url = ?, nsfw = ?, '
      'audience = ?, updated_at = ? '
      'WHERE id = ?',
      [...values, now, r.id],
    );
    if (notify) version.value++;
    return r.id!;
  }

  Future<void> deleteResource(int id, {bool notify = true}) async {
    await database.customStatement(
      'DELETE FROM studio_resources_table WHERE id = ?',
      [id],
    );
    if (notify) version.value++;
  }

  /// Imports resources incrementally (§372): a known URL (or
  /// title+kind without URL) is updated in place with the new
  /// description/tags/NSFW/category/audience — never duplicated
  /// and never blanked by an empty incoming field.
  Future<({int added, int updated, int skipped})> importResources(
    List<StudioResource> incoming,
  ) async {
    final Map<String, StudioResource> byKey = {
      for (final StudioResource r in await allResources()) _resourceKey(r): r,
    };
    int added = 0;
    int updated = 0;
    for (final StudioResource r in incoming) {
      final StudioResource? existing = byKey[_resourceKey(r)];
      if (existing == null) {
        final int id = await saveResource(r);
        byKey[_resourceKey(r)] = r.copyWith(id: id);
        added++;
        continue;
      }
      final StudioResource merged = existing.copyWith(
        kind: r.kind,
        title: r.title.isNotEmpty ? r.title : existing.title,
        description: r.description.isNotEmpty
            ? r.description
            : existing.description,
        category: r.category.isNotEmpty ? r.category : existing.category,
        tags: r.tags.isNotEmpty ? r.tags : existing.tags,
        platform: r.platform.isNotEmpty ? r.platform : existing.platform,
        version: r.version.isNotEmpty ? r.version : existing.version,
        author: r.author.isNotEmpty ? r.author : existing.author,
        license: r.license.isNotEmpty ? r.license : existing.license,
        price: r.price.isNotEmpty ? r.price : existing.price,
        imageUrl: r.imageUrl.isNotEmpty ? r.imageUrl : existing.imageUrl,
        nsfw: r.nsfw || existing.nsfw,
        audience: r.audience,
      );
      await saveResource(merged);
      byKey[_resourceKey(r)] = merged;
      updated++;
    }
    return (added: added, updated: updated, skipped: 0);
  }

  String _resourceKey(StudioResource r) => r.url.isNotEmpty
      ? 'url:${r.url.toLowerCase()}'
      : 'title:${r.kind.name}:${r.title.toLowerCase()}';

  // --- Useful Pages import ----------------------------------------

  /// Imports useful pages incrementally (§372): a known URL is
  /// updated in place as Okami gradually adds description,
  /// tags, NSFW, category/section and audience — never
  /// duplicated, and empty incoming fields never blank what
  /// is already saved.
  Future<({int added, int updated, int skipped})> importUsefulPages(
    List<UsefulPage> incoming,
  ) async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT * FROM useful_pages')
        .get();
    final Map<String, UsefulPage> byUrl = {
      for (final QueryRow r in rows)
        r.read<String>('url').toLowerCase(): UsefulPage.fromRow(r.data),
    };
    int added = 0;
    int updated = 0;
    for (final UsefulPage page in incoming) {
      final UsefulPage? existing = byUrl[page.url.toLowerCase()];
      if (existing == null) {
        await database.customStatement(
          'INSERT INTO useful_pages (title, url, category, '
          'description, tags, custom_category, section_kind, '
          'section_name, audience, nsfw, icon, created_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            page.title,
            page.url,
            page.category.name,
            page.description,
            encodeTagList(page.tags),
            page.customCategory,
            page.sectionKind.name,
            page.sectionName,
            page.audience.name,
            if (page.nsfw) 1 else 0,
            encodeNoteImageField(page.icon),
            DateTime.now().toIso8601String(),
          ],
        );
        byUrl[page.url.toLowerCase()] = page;
        added++;
        continue;
      }
      final UsefulPage merged = existing.copyWith(
        title: page.title.isNotEmpty ? page.title : existing.title,
        category: page.category,
        description: page.description.isNotEmpty
            ? page.description
            : existing.description,
        tags: page.tags.isNotEmpty ? page.tags : existing.tags,
        customCategory: page.customCategory.isNotEmpty
            ? page.customCategory
            : existing.customCategory,
        sectionKind: page.sectionKind,
        sectionName: page.sectionName.isNotEmpty
            ? page.sectionName
            : existing.sectionName,
        audience: page.audience,
        nsfw: page.nsfw || existing.nsfw,
        // §601: re-import never blanks a chosen icon.
        icon: page.icon ?? existing.icon,
      );
      await database.customStatement(
        'UPDATE useful_pages SET title = ?, category = ?, '
        'description = ?, tags = ?, custom_category = ?, '
        'section_kind = ?, section_name = ?, audience = ?, '
        'nsfw = ?, icon = ? WHERE id = ?',
        [
          merged.title,
          merged.category.name,
          merged.description,
          encodeTagList(merged.tags),
          merged.customCategory,
          merged.sectionKind.name,
          merged.sectionName,
          merged.audience.name,
          if (merged.nsfw) 1 else 0,
          encodeNoteImageField(merged.icon),
          existing.id,
        ],
      );
      byUrl[page.url.toLowerCase()] = merged;
      updated++;
    }
    if (added > 0 || updated > 0) version.value++;
    return (added: added, updated: updated, skipped: 0);
  }

  // --- Attachments --------------------------------------------------

  Future<List<StudioAttachment>> attachmentsFor(
    String ownerKind,
    String ownerId,
  ) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_attachments_table '
          'WHERE owner_kind = ? AND owner_id = ? '
          'ORDER BY created_at ASC, id ASC',
          variables: [
            Variable.withString(ownerKind),
            Variable.withString(ownerId),
          ],
        )
        .get();
    return rows.map((r) => StudioAttachment.fromRow(r.data)).toList();
  }

  Future<int> addAttachment(StudioAttachment a) async {
    await database.customStatement(
      'INSERT INTO studio_attachments_table (owner_kind, '
      'owner_id, name, path, original_path, mode, size_bytes, '
      'created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        a.ownerKind,
        a.ownerId,
        a.name,
        a.path,
        a.originalPath,
        a.mode.name,
        a.sizeBytes,
        DateTime.now().toIso8601String(),
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  /// Relink: the same attachment row now points at a newly
  /// picked file (its name/size/mode follow the new file). The
  /// previously linked/copied file is not deleted here — the
  /// caller decides with [AttachmentFiles.deleteOwnCopy].
  Future<void> relinkAttachment(
    StudioAttachment a, {
    required String name,
    required String path,
    required String originalPath,
    required AttachmentMode mode,
    required int sizeBytes,
  }) async {
    await database.customStatement(
      'UPDATE studio_attachments_table SET name = ?, path = ?, '
      'original_path = ?, mode = ?, size_bytes = ? WHERE id = ?',
      [name, path, originalPath, mode.name, sizeBytes, a.id],
    );
    version.value++;
  }

  /// Removes the attachment row only. Deleting the app's own
  /// copy (never the original) is [AttachmentFiles.deleteOwnCopy],
  /// called by the UI after this.
  Future<void> removeAttachment(int id) async {
    await database.customStatement(
      'DELETE FROM studio_attachments_table WHERE id = ?',
      [id],
    );
    version.value++;
  }
}
