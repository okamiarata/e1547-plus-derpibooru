import 'dart:convert';

import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:flutter/foundation.dart';

/// Whether a [StudioNote] is a short note or a journal entry.
enum StudioNoteType {
  note('Note'),
  journal('Journal');

  const StudioNoteType(this.label);

  final String label;

  static StudioNoteType fromName(String? name) =>
      StudioNoteType.values.firstWhere(
        (type) => type.name == name,
        orElse: () => StudioNoteType.note,
      );
}

/// How a journal's hero image shows: one image large, or a grid
/// of images.
enum NoteHeroMode {
  single('Single'),
  grid('Grid');

  const NoteHeroMode(this.label);

  final String label;

  static NoteHeroMode? fromName(String? name) {
    if (name == null) return null;
    for (final NoteHeroMode mode in NoteHeroMode.values) {
      if (mode.name == name) return mode;
    }
    return null;
  }
}

/// One image attached to a note/journal. [kind] is `'file'` (a
/// local file name in the notes folder), `'url'` (a direct image
/// URL) or `'post'` (a post link, resolved to its image URL by
/// the caller); [value] is the file name, URL or link.
@immutable
class NoteImage {
  const NoteImage({required this.kind, required this.value});

  factory NoteImage.fromJson(Map<String, dynamic> json) => NoteImage(
    kind: json['kind'] as String? ?? 'url',
    value: json['value'] as String? ?? '',
  );

  factory NoteImage.file(String fileName) =>
      NoteImage(kind: 'file', value: fileName);

  factory NoteImage.url(String url) => NoteImage(kind: 'url', value: url);

  factory NoteImage.post(String postUrl) =>
      NoteImage(kind: 'post', value: postUrl);

  final String kind;

  final String value;

  bool get isFile => kind == 'file';

  bool get isPost => kind == 'post';

  Map<String, dynamic> toJson() => {'kind': kind, 'value': value};

  @override
  bool operator ==(Object other) =>
      other is NoteImage && other.kind == kind && other.value == value;

  @override
  int get hashCode => Object.hash(kind, value);
}

/// §601: one image in a single TEXT column (Resource icon,
/// Useful Page icon). A plain image URL stays stored as the
/// bare URL — rows saved before §601 and imports/exports
/// keep working untouched; a local file or post link is
/// stored as NoteImage JSON, like the Shop List hover (§576).
String encodeNoteImageField(NoteImage? image) => image == null
    ? ''
    : image.kind == 'url'
    ? image.value
    : jsonEncode(image.toJson());

/// §601: reads [encodeNoteImageField] back. A bare value is
/// an image URL; a JSON object is a file/post NoteImage. A
/// corrupt value never blocks the row — it reads as no icon
/// and the favicon fallback shows instead.
NoteImage? decodeNoteImageField(Object? raw) {
  if (raw is Map) {
    final NoteImage image = NoteImage.fromJson(
      raw.map((k, v) => MapEntry('$k', v)),
    );
    return image.value.trim().isEmpty ? null : image;
  }
  final String value = (raw as String? ?? '').trim();
  if (value.isEmpty) return null;
  if (value.startsWith('{')) {
    try {
      final Object? decoded = jsonDecode(value);
      if (decoded is Map) return decodeNoteImageField(decoded);
    } on FormatException {
      return null;
    }
    return null;
  }
  return NoteImage.url(value);
}

/// One link from a note/journal to any content of the app.
/// [targetType] is the kind of target (`'work'`, `'manual'`,
/// `'character'`, `'contact'`, `'feed'`, `'reference'`,
/// `'image'`, `'note'`, `'journal'`, `'lore'`, `'comic'`,
/// `'folder'`, `'story'`, `'material'`, `'wiki'`, …);
/// [targetId] is the row id when the target has one (a work, a
/// character, a contact, a story, a material, a wiki entry…);
/// [targetLink] is the URL when the target is a link (a feed
/// item, a post) instead of a row — and, for `'comic'` and
/// `'folder'` (§142), the target's string id, since comics and
/// section folders have no row id.
@immutable
class NoteLink {
  const NoteLink({required this.targetType, this.targetId, this.targetLink});

  factory NoteLink.fromJson(Map<String, dynamic> json) => NoteLink(
    targetType: json['target_type'] as String? ?? '',
    targetId: json['target_id'] as int?,
    targetLink: json['target_link'] as String?,
  );

  final String targetType;

  final int? targetId;

  final String? targetLink;

  Map<String, dynamic> toJson() => {
    'target_type': targetType,
    'target_id': targetId,
    'target_link': targetLink,
  };

  @override
  bool operator ==(Object other) =>
      other is NoteLink &&
      other.targetType == targetType &&
      other.targetId == targetId &&
      other.targetLink == targetLink;

  @override
  int get hashCode => Object.hash(targetType, targetId, targetLink);
}

/// One journal entry / note.
///
/// A note can be linked to a work item ([workId] — a request or a
/// project) or live unlinked in the journal. Round 25 makes the
/// section global (visible in all modes, between History and
/// Tasks) and splits notes from journals: a [StudioNoteType.note]
/// is short (1000 characters on the content) with a title, linked
/// content and attached images (shown in a grid); a
/// [StudioNoteType.journal] is a feed-like Card — text, header,
/// tags, title, subtitle, and ordered [blocks] the user arranges
/// (the shared text/block engine — see [JournalBlock]).
///
/// Stored locally in the app's Drift database
/// (`studio_notes_table`, raw SQL — no generated table code; see
/// StudioRepository). [tags], [images], [blocks] and [links] are
/// JSON columns.
class StudioNote {
  StudioNote({
    this.id,
    required this.title,
    this.body = '',
    this.workId,
    this.type = StudioNoteType.note,
    this.tags = const [],
    this.images = const [],
    this.blocks = const [],
    this.links = const [],
    this.subtitle,
    this.heroImage,
    this.heroMode,
    this.category = FeedCategory.general,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a note from a `studio_notes_table` row
  /// (`QueryRow.data`).
  factory StudioNote.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    List<String> stringList(Object? raw) {
      if (raw is String && raw.isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(raw);
          if (decoded is List) {
            return decoded.map((item) => item.toString()).toList();
          }
        } on FormatException {
          return [];
        }
      }
      return [];
    }

    List<NoteImage> images = [];
    final Object? rawImages = row['images'];
    if (rawImages is String && rawImages.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawImages);
        if (decoded is List) {
          images = decoded
              .whereType<Map<String, dynamic>>()
              .map(NoteImage.fromJson)
              .toList();
        }
      } on FormatException {
        images = [];
      }
    }

    List<NoteLink> links = [];
    final Object? rawLinks = row['links'];
    if (rawLinks is String && rawLinks.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawLinks);
        if (decoded is List) {
          links = decoded
              .whereType<Map<String, dynamic>>()
              .map(NoteLink.fromJson)
              .toList();
        }
      } on FormatException {
        links = [];
      }
    }

    return StudioNote(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      body: row['body'] as String? ?? '',
      workId: row['work_id'] as int?,
      type: StudioNoteType.fromName(row['type'] as String?),
      tags: stringList(row['tags']),
      images: images,
      blocks: journalBlocksFromJson(row['blocks'] as String?),
      links: links,
      subtitle: row['subtitle'] as String?,
      heroImage: row['hero_image'] as String?,
      heroMode: NoteHeroMode.fromName(row['hero_mode'] as String?),
      category: FeedCategory.fromName(row['category'] as String?),
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioNote.fromJson(Map<String, dynamic> json) =>
      StudioNote.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String title;

  final String body;

  /// The request or project this note is about, if any.
  final int? workId;

  /// Note or journal. Rows written before schema v22 read as
  /// note.
  final StudioNoteType type;

  /// The tags (journals carry them; the Feeds search matches
  /// them for favorited journals). Rows written before schema
  /// v22 read as no tags.
  final List<String> tags;

  /// The attached images (notes show them in a grid). Each
  /// entry is a file, a URL or a post link — see [NoteImage].
  final List<NoteImage> images;

  /// The ordered content blocks (journals — the shared
  /// text/block engine; see [JournalBlock]). Empty for plain
  /// notes, which keep their text in [body].
  final List<JournalBlock> blocks;

  /// The content this note/journal links to — requests,
  /// projects, commissions, artworks, characters, contacts,
  /// feeds, references, images, lore… See [NoteLink].
  final List<NoteLink> links;

  /// The journal's caption/subtitle (journals only).
  final String? subtitle;

  /// The journal's hero image (a file name, URL or post link —
  /// same values as [NoteImage]).
  final String? heroImage;

  /// How the hero shows: one image large, or a grid.
  final NoteHeroMode? heroMode;

  /// The feed category the journal appears under in Feeds (see
  /// [FeedCategory]) — picked when the journal is created.
  /// Rows written before schema v23 read as general.
  final FeedCategory category;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// True when this is a journal entry.
  bool get isJournal => type == StudioNoteType.journal;

  /// The plain text of the blocks, for previews — the text
  /// blocks joined; empty when there are no blocks.
  String get blocksPlainText => blocks
      .where((block) => block.type == JournalBlockType.text)
      .map((block) => block.text)
      .join('\n\n');

  /// §489: the complete journal content for export, in
  /// block order — text, headings, images with captions,
  /// grids, tables and links — so Markdown/PDF/EPUB carry
  /// the real journal, not only its text blocks.
  String get exportBody {
    final List<String> parts = [];
    void image(JournalBlock block) {
      if (block.imageValue.isEmpty) return;
      final String caption = block.imageCaption ?? '';
      parts.add('![$caption](${block.imageValue})');
      if (caption.isNotEmpty) parts.add('*$caption*');
    }

    for (final JournalBlock block in blocks) {
      switch (block.type) {
        case JournalBlockType.text:
          if (block.text.trim().isNotEmpty) parts.add(block.text.trim());
        case JournalBlockType.heading:
          if (block.text.trim().isNotEmpty) {
            parts.add('${'#' * block.headingLevel} ${block.text.trim()}');
          }
        case JournalBlockType.image:
          image(block);
        case JournalBlockType.grid:
          for (final JournalBlock element in block.gridElements) {
            if (element.type == JournalBlockType.image) image(element);
          }
        case JournalBlockType.table:
          final List<List<String>> rows = block.tableRows;
          if (rows.isNotEmpty) {
            parts.add(rows.first.join(' | '));
            parts.add(rows.first.map((_) => '---').join(' | '));
            for (final List<String> row in rows.skip(1)) {
              parts.add(row.join(' | '));
            }
          }
        case JournalBlockType.link:
          final String? url = block.linkUrl;
          if (url != null && url.isNotEmpty) {
            parts.add('[${block.linkTitle ?? url}]($url)');
            if (block.linkDescription?.isNotEmpty ?? false) {
              parts.add(block.linkDescription!);
            }
          }
        default:
          // §512: character/post/reference/video/music/file/
          // work/manual blocks export all their readable
          // data, not only a title.
          final String label =
              block.data['title'] as String? ??
              block.data['name'] as String? ??
              block.type.label;
          final List<String> values = [
            for (final MapEntry<String, Object?> entry in block.data.entries)
              if (entry.value != null &&
                  '${entry.value}'.trim().isNotEmpty &&
                  entry.key != 'title' &&
                  entry.key != 'name')
                '${entry.key}: ${entry.value}',
          ];
          parts.add(['**$label**', ...values].join('\n'));
      }
    }
    // §512: plain body travels even beside blocks (it was
    // dropped whenever blocks existed), and every link
    // travels with its type/id, not only feed links.
    if (body.trim().isNotEmpty &&
        !parts.any((part) => part.trim() == body.trim())) {
      parts.insert(0, body.trim());
    }
    for (final NoteLink link in links) {
      final String label = [
        link.targetType,
        if (link.targetId != null) '#${link.targetId}',
      ].join(' ');
      if (link.targetLink?.isNotEmpty ?? false) {
        parts.add('[$label](${link.targetLink})');
      } else if (label.trim().isNotEmpty) {
        parts.add(label);
      }
    }
    return parts.join('\n\n');
  }

  /// §489: every image of the journal for export — hero,
  /// attached images and block/grid images, deduplicated.
  List<String> get exportImages => {
    if (heroImage?.isNotEmpty ?? false) heroImage!,
    for (final NoteImage image in images) image.value,
    for (final JournalBlock block in blocks) ...[
      if (block.type == JournalBlockType.image && block.imageValue.isNotEmpty)
        block.imageValue,
      if (block.type == JournalBlockType.grid)
        for (final JournalBlock element in block.gridImages)
          if (element.imageValue.isNotEmpty) element.imageValue,
      if (block.type == JournalBlockType.video &&
          (block.videoPoster?.isNotEmpty ?? false))
        block.videoPoster!,
    ],
  }.toList();

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'work_id': workId,
    'type': type.name,
    'tags': jsonEncode(tags),
    'images': jsonEncode(images.map((image) => image.toJson()).toList()),
    'blocks': journalBlocksToJson(blocks),
    'links': jsonEncode(links.map((link) => link.toJson()).toList()),
    'subtitle': subtitle,
    'hero_image': heroImage,
    'hero_mode': heroMode?.name,
    'category': category.name,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioNote copyWith({
    int? id,
    String? title,
    String? body,
    int? workId,
    StudioNoteType? type,
    List<String>? tags,
    List<NoteImage>? images,
    List<JournalBlock>? blocks,
    List<NoteLink>? links,
    String? subtitle,
    String? heroImage,
    NoteHeroMode? heroMode,
    FeedCategory? category,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [workId] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearWorkId = false,

    /// Clears [subtitle].
    bool clearSubtitle = false,

    /// Clears [heroImage].
    bool clearHeroImage = false,

    /// Clears [heroMode].
    bool clearHeroMode = false,
  }) => StudioNote(
    id: id ?? this.id,
    title: title ?? this.title,
    body: body ?? this.body,
    workId: clearWorkId ? null : (workId ?? this.workId),
    type: type ?? this.type,
    tags: tags ?? this.tags,
    images: images ?? this.images,
    blocks: blocks ?? this.blocks,
    links: links ?? this.links,
    subtitle: clearSubtitle ? null : (subtitle ?? this.subtitle),
    heroImage: clearHeroImage ? null : (heroImage ?? this.heroImage),
    heroMode: clearHeroMode ? null : (heroMode ?? this.heroMode),
    category: category ?? this.category,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
