import 'dart:convert';

import 'package:flutter/foundation.dart';

/// One block of the shared text/block engine (round 25).
///
/// The Journal editor, story chapters, Lore/Wiki entries, notes
/// and any future text-writing surface all write the same shape:
/// an ordered list of blocks, each with a `type` and a `data`
/// payload whose keys depend on the type:
///
/// - `text`: `{'text': String}` — a paragraph of plain text.
/// - `heading`: `{'text': String, 'level': int}` — a heading,
///   level 1–6 (wiki article headings and manual section
///   titles); renders bold and larger, bigger for lower levels.
/// - `image`: `{'kind': 'file' | 'url' | 'post', 'value': String,
///   'caption': String?}` — an image by local file name, direct
///   URL, or post link (resolved to its image URL by the caller,
///   like the References links).
/// - `grid`: `{'images': [image payload, ...]}` — several images
///   shown together in a grid; each entry has the same payload
///   as an image block (`kind`, `value`, `caption`).
/// - `table`: `{'rows': [[cell, ...], ...], 'hasHeader': bool}` —
///   a table; the first row is the header when `hasHeader` is
///   true (a wiki table with `<th>` cells, or a DText `[table]`
///   whose first row uses `[th]`), else a plain first row.
/// - `character`: `{'character_id': int}` — a character from the
///   gallery (own character or mainstream).
/// - `post`: `{'url': String}` — a gallery post link.
/// - `reference`: `{'reference_id': int}` — a studio reference.
/// - `context`: `{'lore_entry_id': int}` — a Lore/Wiki entry
///   this text refers to.
/// - `link`: `{'url': String, 'title': String?,
///   'description': String?}` — a link rendered as a card, not
///   bare text; `title` and `description` are the user's own
///   words (nothing fetches the page's metadata).
///
/// Blocks are stored as a JSON list in a TEXT column
/// (`studio_notes_table.blocks`, `character_chapters_table.blocks`,
/// `lore_entries.blocks`) — same pattern as character images and
/// tags. Unknown block types read back as [JournalBlockType.text]
/// with their payload kept in `data`, never thrown on.
enum JournalBlockType {
  text('Text'),
  heading('Heading'),
  image('Image'),
  grid('Image grid'),
  table('Table'),
  character('Character'),
  post('Post'),
  reference('Reference'),
  context('Context'),
  link('Link');

  const JournalBlockType(this.label);

  final String label;

  static JournalBlockType fromName(String? name) =>
      JournalBlockType.values.firstWhere(
        (type) => type.name == name,
        orElse: () => JournalBlockType.text,
      );
}

/// One ordered element of a note/journal, a story chapter or a
/// lore entry. The block-type list above documents the payload
/// shape per type. The factories below are the only way the UI
/// builds blocks; [JournalBlock.fromJson] is the tolerant reader
/// for stored JSON.
@immutable
class JournalBlock {
  const JournalBlock({required this.type, this.data = const {}});

  /// A text paragraph.
  factory JournalBlock.text(String text) =>
      JournalBlock(type: JournalBlockType.text, data: {'text': text});

  /// A heading: [level] 1–6, clamped (a wiki `h1` is level 1,
  /// a DText `h6.` is level 6).
  factory JournalBlock.heading(String text, {int level = 2}) => JournalBlock(
    type: JournalBlockType.heading,
    data: {'text': text, 'level': level.clamp(1, 6)},
  );

  /// An image: [kind] is `'file'` (a local file name), `'url'`
  /// (a direct image URL) or `'post'` (a post link).
  factory JournalBlock.image({
    required String kind,
    required String value,
    String? caption,
  }) => JournalBlock(
    type: JournalBlockType.image,
    data: {
      'kind': kind,
      'value': value,
      if (caption != null) 'caption': caption,
    },
  );

  /// An image grid: [images] are image blocks — only their
  /// payloads are stored, each with the same shape as an image
  /// block (`kind`, `value`, `caption`). Non-image blocks are
  /// dropped, never stored.
  factory JournalBlock.grid(List<JournalBlock> images) => JournalBlock(
    type: JournalBlockType.grid,
    data: {
      'images': images
          .where((block) => block.type == JournalBlockType.image)
          .map((block) => block.data)
          .toList(),
    },
  );

  /// A table: [rows] are the cell texts, row by row; the first
  /// row is the header when [hasHeader] is true (a wiki table
  /// with `<th>` cells, or a DText `[table]` / `[ltable]` whose
  /// first row uses `[th]` / is the pipe header row).
  factory JournalBlock.table(
    List<List<String>> rows, {
    bool hasHeader = true,
  }) => JournalBlock(
    type: JournalBlockType.table,
    data: {'rows': rows, 'hasHeader': hasHeader},
  );

  /// A character from the gallery.
  factory JournalBlock.character(int characterId) => JournalBlock(
    type: JournalBlockType.character,
    data: {'character_id': characterId},
  );

  /// A gallery post link.
  factory JournalBlock.post(String url) =>
      JournalBlock(type: JournalBlockType.post, data: {'url': url});

  /// A studio reference.
  factory JournalBlock.reference(int referenceId) => JournalBlock(
    type: JournalBlockType.reference,
    data: {'reference_id': referenceId},
  );

  /// A Lore/Wiki entry this text refers to.
  factory JournalBlock.context(int loreEntryId) => JournalBlock(
    type: JournalBlockType.context,
    data: {'lore_entry_id': loreEntryId},
  );

  /// A link rendered as a card: [url] is the link, [title] and
  /// [description] are the user's own words for the card (the
  /// card falls back to the link's host when no title is given).
  factory JournalBlock.link({
    required String url,
    String? title,
    String? description,
  }) => JournalBlock(
    type: JournalBlockType.link,
    data: {
      'url': url,
      if (title != null) 'title': title,
      if (description != null) 'description': description,
    },
  );

  factory JournalBlock.fromJson(Map<String, dynamic> json) => JournalBlock(
    type: JournalBlockType.fromName(json['type'] as String?),
    data: json['data'] is Map<String, dynamic>
        ? json['data'] as Map<String, dynamic>
        : const {},
  );

  final JournalBlockType type;

  /// The payload — see [JournalBlockType] for the keys per type.
  final Map<String, dynamic> data;

  /// The text of a text block, else ''.
  String get text => data['text'] as String? ?? '';

  /// The level of a heading block (1–6, default 2).
  int get headingLevel {
    final int level = (data['level'] as num?)?.toInt() ?? 2;
    return level.clamp(1, 6);
  }

  /// The rows of a table block, as cell texts (malformed rows
  /// are skipped, never thrown on).
  List<List<String>> get tableRows {
    final Object? raw = data['rows'];
    if (raw is! List) return const [];
    return raw
        .whereType<List>()
        .map((row) => row.map((cell) => cell?.toString() ?? '').toList())
        .toList();
  }

  /// Whether a table block's first row is its header.
  bool get tableHasHeader => data['hasHeader'] as bool? ?? true;

  /// The kind of an image block (`'file'` / `'url'` / `'post'`).
  String get imageKind => data['kind'] as String? ?? 'url';

  /// The file name / URL / post link of an image block.
  String get imageValue => data['value'] as String? ?? '';

  /// The caption of an image block, if any.
  String? get imageCaption => data['caption'] as String?;

  /// The images of a grid block, as image blocks (malformed
  /// entries are skipped, never thrown on).
  List<JournalBlock> get gridImages {
    final Object? raw = data['images'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map((entry) => JournalBlock(type: JournalBlockType.image, data: entry))
        .toList();
  }

  /// The gallery character id of a character block, if any.
  int? get characterId => data['character_id'] as int?;

  /// The post URL of a post block, if any.
  String? get postUrl => data['url'] as String?;

  /// The studio reference id of a reference block, if any.
  int? get referenceId => data['reference_id'] as int?;

  /// The lore entry id of a context block, if any.
  int? get loreEntryId => data['lore_entry_id'] as int?;

  /// The URL of a link block, if any.
  String? get linkUrl => data['url'] as String?;

  /// The card title of a link block, if the user gave one.
  String? get linkTitle => data['title'] as String?;

  /// The card description of a link block, if the user gave one.
  String? get linkDescription => data['description'] as String?;

  Map<String, dynamic> toJson() => {'type': type.name, 'data': data};

  JournalBlock copyWith({JournalBlockType? type, Map<String, dynamic>? data}) =>
      JournalBlock(type: type ?? this.type, data: data ?? this.data);

  @override
  bool operator ==(Object other) =>
      other is JournalBlock &&
      other.type == type &&
      jsonEncode(other.data) == jsonEncode(data);

  @override
  int get hashCode => Object.hash(type, jsonEncode(data));
}

/// Reads a JSON list of [JournalBlock]s (a `blocks` TEXT
/// column): a bad value reads as no blocks, never throws.
List<JournalBlock> journalBlocksFromJson(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(JournalBlock.fromJson)
        .toList();
  } on Exception catch (_) {
    return const [];
  }
}

/// Writes a list of [JournalBlock]s as the JSON a `blocks`
/// column stores.
String journalBlocksToJson(List<JournalBlock> blocks) =>
    jsonEncode(blocks.map((block) => block.toJson()).toList());
