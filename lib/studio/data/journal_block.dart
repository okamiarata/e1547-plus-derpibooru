import 'dart:convert';

import 'package:flutter/foundation.dart';

/// One block of the shared text/block engine (round 25).
///
/// The Journal editor, story chapters, Lore/Wiki entries, notes
/// and any future text-writing surface all write the same shape:
/// an ordered list of blocks, each with a `type` and a `data`
/// payload whose keys depend on the type:
///
/// - `text`: `{'text': String, 'spans': [...]?}` — a paragraph.
///   The plain text is always present for search/editor use;
///   optional spans preserve inline hyperlinks.
/// - `heading`: `{'text': String, 'level': int, 'spans': [...]?}`
///   — a heading, level 1–6 (wiki article headings and manual
///   section titles); renders bold and larger, bigger for lower
///   levels.
/// - `image`: `{'kind': 'file' | 'url' | 'post', 'value': String,
///   'caption': String?, 'captionSpans': [...]?,
///   'width': int?, 'height': int?, 'referer': String?}` — an
///   image by local file name, direct URL, or post link
///   (resolved to its image URL by the caller, like the
///   References links).
/// - `grid`: `{'images': [image payload, ...]}` — several images
///   shown together in a grid; each entry has the same payload
///   as an image block (`kind`, `value`, `caption`).
/// - `table`: `{'rows': [[cell, ...], ...], 'hasHeader': bool,
///   'cellSpans': [[[span, ...], ...], ...]?,
///   'cellBlocks': [[[block, ...], ...], ...]?}` — a table; the
///   optional `cellBlocks` (§143) holds element blocks (image,
///   post, character, link…) inside each cell, aligned with
///   `rows`; nested tables are not stored.
///   first row is the header when `hasHeader` is true (a wiki
///   table with `<th>` cells, or a DText `[table]` whose first
///   row uses `[th]`), else a plain first row. Cell spans
///   preserve hyperlinks inside cells.
/// - `video`: `{'url': String, 'poster': String?,
///   'caption': String?, 'captionSpans': [...]?,
///   'referer': String?}` — a direct video file or embed page.
/// - `character`: `{'character_id': int}` — a character from the
///   gallery (own character or mainstream).
/// - `post`: `{'url': String}` — a gallery post link.
/// - `reference`: `{'reference_id': int}` — a studio reference.
/// - `context`: `{'lore_entry_id': int}` — a Lore/Wiki entry
///   this text refers to.
/// - `folder`: `{'folder_id': String, 'section': String,
///   'caption': String?}` — a section folder (§142, caption §164).
/// - `comic`: `{'comic_id': String, 'scope': String,
///   'caption': String?}` — a Creator (`creator`) or Fiction
///   (`fiction`) comic (§142, caption §164).
/// - `material` / `template` / `work` / `manual`:
///   `{'item_id': int, 'caption': String?}` — a Creator item
///   (§164): a material, a custom template, a request/project
///   work, or a published work (artwork / commission / YCH /
///   fan art / art trade / custom category).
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
  folder('Folder'),
  comic('Comic'),
  material('Material'),
  template('Custom Template'),
  work('Request / Project'),
  manual('Published work'),
  link('Link'),
  video('Video'),
  music('Music'),
  file('File');

  const JournalBlockType(this.label);

  final String label;

  static JournalBlockType fromName(String? name) =>
      JournalBlockType.values.firstWhere(
        (type) => type.name == name,
        orElse: () => JournalBlockType.text,
      );
}

/// The element types a grid can hold (§166).
const Set<JournalBlockType> gridElementTypes = {
  JournalBlockType.image,
  JournalBlockType.post,
  JournalBlockType.material,
  JournalBlockType.folder,
  JournalBlockType.comic,
  JournalBlockType.character,
};

/// One run of text inside a text, heading, table-cell or
/// caption payload. [url] is present only for a hyperlink; the
/// renderer colors it with the active theme accent and resolves
/// known in-app destinations instead of using a source site's
/// link color or browser.
@immutable
class JournalTextSpan {
  const JournalTextSpan({required this.text, this.url});

  factory JournalTextSpan.fromJson(Map<String, dynamic> json) =>
      JournalTextSpan(
        text: json['text'] as String? ?? '',
        url: json['url'] as String?,
      );

  final String text;
  final String? url;

  Map<String, dynamic> toJson() => {
    'text': text,
    if (url != null && url!.isNotEmpty) 'url': url,
  };

  @override
  bool operator ==(Object other) =>
      other is JournalTextSpan && other.text == text && other.url == url;

  @override
  int get hashCode => Object.hash(text, url);
}

/// Parses stored span JSON tolerantly. Malformed entries are
/// skipped; an empty result means the caller should use the
/// block's plain text.
List<JournalTextSpan> journalTextSpansFromJson(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map<String, dynamic>>()
      .map(JournalTextSpan.fromJson)
      .where((span) => span.text.isNotEmpty)
      .toList();
}

/// Serializes spans only when at least one carries a link. Plain
/// runs do not need a second copy of the text in storage.
List<Map<String, dynamic>>? journalTextSpansToJson(
  List<JournalTextSpan>? spans,
) {
  if (spans == null || spans.isEmpty) return null;
  if (!spans.any((span) => span.url != null && span.url!.isNotEmpty)) {
    return null;
  }
  return spans.map((span) => span.toJson()).toList();
}

/// One ordered element of a note/journal, a story chapter or a
/// lore entry. The block-type list above documents the payload
/// shape per type. The factories below are the only way the UI
/// builds blocks; [JournalBlock.fromJson] is the tolerant reader
/// for stored JSON.
@immutable
class JournalBlock {
  const JournalBlock({required this.type, this.data = const {}});

  /// A text paragraph, optionally with linked [spans]. When
  /// spans are supplied their joined text is authoritative, so
  /// plain-text search and editing can never drift from the
  /// rendered links.
  factory JournalBlock.text(String text, {List<JournalTextSpan>? spans}) {
    final List<JournalTextSpan>? usable =
        spans != null && spans.any((span) => span.text.isNotEmpty)
        ? spans
        : null;
    return JournalBlock(
      type: JournalBlockType.text,
      data: {
        'text': usable?.map((span) => span.text).join() ?? text,
        if (journalTextSpansToJson(usable) != null)
          'spans': journalTextSpansToJson(usable),
      },
    );
  }

  /// A heading: [level] 1–6, clamped (a wiki `h1` is level 1,
  /// a DText `h6.` is level 6).
  factory JournalBlock.heading(
    String text, {
    int level = 2,
    List<JournalTextSpan>? spans,
  }) {
    final List<JournalTextSpan>? usable =
        spans != null && spans.any((span) => span.text.isNotEmpty)
        ? spans
        : null;
    return JournalBlock(
      type: JournalBlockType.heading,
      data: {
        'text': usable?.map((span) => span.text).join() ?? text,
        'level': level.clamp(1, 6),
        if (journalTextSpansToJson(usable) != null)
          'spans': journalTextSpansToJson(usable),
      },
    );
  }

  /// An image: [kind] is `'file'` (a local file name), `'url'`
  /// (a direct image URL) or `'post'` (a post link).
  factory JournalBlock.image({
    required String kind,
    required String value,
    String? caption,
    List<JournalTextSpan>? captionSpans,
    int? width,
    int? height,
    String? referer,
  }) => JournalBlock(
    type: JournalBlockType.image,
    data: {
      'kind': kind,
      'value': value,
      if (caption != null) 'caption': caption,
      if (journalTextSpansToJson(captionSpans) != null)
        'captionSpans': journalTextSpansToJson(captionSpans),
      if (width != null && width > 0) 'width': width,
      if (height != null && height > 0) 'height': height,
      if (referer != null && referer.isNotEmpty) 'referer': referer,
    },
  );

  /// A grid (§143 images; §166 mixed elements): images, posts,
  /// materials, folders, comics and characters, each stored as
  /// its block payload plus its type. Entries saved before
  /// §166 have no type and read back as images.
  factory JournalBlock.grid(List<JournalBlock> elements, {String? caption}) =>
      JournalBlock(
        type: JournalBlockType.grid,
        data: {
          if (caption != null && caption.isNotEmpty) 'caption': caption,
          'images': elements
              .where((block) => gridElementTypes.contains(block.type))
              .map(
                (block) => <String, dynamic>{
                  'type': block.type.name,
                  ...block.data,
                },
              )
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
    String? caption,
    List<List<List<JournalTextSpan>>>? cellSpans,
    List<List<List<JournalBlock>>>? cellBlocks,
  }) {
    final bool hasLinkedCells =
        cellSpans != null &&
        cellSpans.any(
          (row) => row.any(
            (cell) =>
                cell.any((span) => span.url != null && span.url!.isNotEmpty),
          ),
        );
    return JournalBlock(
      type: JournalBlockType.table,
      data: {
        'rows': rows,
        'hasHeader': hasHeader,
        if (caption != null && caption.isNotEmpty) 'caption': caption,
        if (hasLinkedCells)
          'cellSpans': [
            for (final List<List<JournalTextSpan>> row in cellSpans)
              [
                for (final List<JournalTextSpan> cell in row)
                  cell.map((span) => span.toJson()).toList(),
              ],
          ],
        if (cellBlocks != null &&
            cellBlocks.any(
              (row) => row.any(
                (cell) =>
                    cell.any((block) => block.type != JournalBlockType.table),
              ),
            ))
          'cellBlocks': [
            for (final List<List<JournalBlock>> row in cellBlocks)
              [
                for (final List<JournalBlock> cell in row)
                  [
                    for (final JournalBlock block in cell)
                      if (block.type != JournalBlockType.table) block.toJson(),
                  ],
              ],
          ],
      },
    );
  }

  /// A character from the gallery.
  factory JournalBlock.character(int characterId, {String? caption}) =>
      JournalBlock(
        type: JournalBlockType.character,
        data: {
          'character_id': characterId,
          if (caption != null && caption.isNotEmpty) 'caption': caption,
        },
      );

  /// A gallery post link.
  factory JournalBlock.post(String url, {String? caption}) => JournalBlock(
    type: JournalBlockType.post,
    data: {
      'url': url,
      if (caption != null && caption.isNotEmpty) 'caption': caption,
    },
  );

  /// A studio reference.
  factory JournalBlock.reference(int referenceId, {String? caption}) =>
      JournalBlock(
        type: JournalBlockType.reference,
        data: {
          'reference_id': referenceId,
          if (caption != null && caption.isNotEmpty) 'caption': caption,
        },
      );

  /// A Lore/Wiki entry this text refers to.
  factory JournalBlock.context(int loreEntryId, {String? caption}) =>
      JournalBlock(
        type: JournalBlockType.context,
        data: {
          'lore_entry_id': loreEntryId,
          if (caption != null && caption.isNotEmpty) 'caption': caption,
        },
      );

  factory JournalBlock.folder(
    String folderId,
    String section, {
    String? caption,
  }) => JournalBlock(
    type: JournalBlockType.folder,
    data: {
      'folder_id': folderId,
      'section': section,
      if (caption != null && caption.isNotEmpty) 'caption': caption,
    },
  );

  /// A Creator or Fiction comic (§142): [scope] is `'creator'`
  /// or `'fiction'`, the same scope the Comics pages use.
  factory JournalBlock.comic(String comicId, String scope, {String? caption}) =>
      JournalBlock(
        type: JournalBlockType.comic,
        data: {
          'comic_id': comicId,
          'scope': scope,
          if (caption != null && caption.isNotEmpty) 'caption': caption,
        },
      );

  /// A Creator item (§164): [type] is material / template /
  /// work / manual, [itemId] its row id.
  factory JournalBlock.creatorItem(
    JournalBlockType type,
    int itemId, {
    String? caption,
  }) => JournalBlock(
    type: type,
    data: {
      'item_id': itemId,
      if (caption != null && caption.isNotEmpty) 'caption': caption,
    },
  );

  /// A link rendered as a card: [url] is the link, [title] and
  /// [description] are the user's own words for the card (the
  /// card falls back to the link's host when no title is given).
  factory JournalBlock.link({
    required String url,
    String? title,
    String? description,
    String? caption,
  }) => JournalBlock(
    type: JournalBlockType.link,
    data: {
      'url': url,
      if (title != null) 'title': title,
      if (description != null) 'description': description,
      if (caption != null && caption.isNotEmpty) 'caption': caption,
    },
  );

  /// A video (§143): [kind] is where it comes from — `'url'`
  /// (direct file or embed page), `'post'` (a gallery post
  /// link) or `'file'` (a stored local file name). The hover
  /// cover is [poster] with [posterKind] (`'url'` / `'post'` /
  /// `'file'`, the NoteImage kinds); without one the renderer
  /// detects it from the post or the page (YouTube thumbnail).
  factory JournalBlock.video({
    required String url,
    String kind = 'url',
    String? poster,
    String? posterKind,
    String? caption,
    List<JournalTextSpan>? captionSpans,
    String? referer,
  }) => JournalBlock(
    type: JournalBlockType.video,
    data: {
      'url': url,
      if (kind != 'url') 'kind': kind,
      if (poster != null && poster.isNotEmpty) 'poster': poster,
      if (poster != null &&
          poster.isNotEmpty &&
          posterKind != null &&
          posterKind != 'url')
        'poster_kind': posterKind,
      if (caption != null) 'caption': caption,
      if (journalTextSpansToJson(captionSpans) != null)
        'captionSpans': journalTextSpansToJson(captionSpans),
      if (referer != null && referer.isNotEmpty) 'referer': referer,
    },
  );

  /// A music/audio block (§143), the audio twin of
  /// [JournalBlock.video]: same source kinds and hover cover,
  /// opened in the shared audio viewer.
  factory JournalBlock.music({
    required String url,
    String kind = 'url',
    String? title,
    String? poster,
    String? posterKind,
    String? caption,
    String? referer,
  }) => JournalBlock(
    type: JournalBlockType.music,
    data: {
      'url': url,
      if (kind != 'url') 'kind': kind,
      if (title != null && title.isNotEmpty) 'title': title,
      if (poster != null && poster.isNotEmpty) 'poster': poster,
      if (poster != null &&
          poster.isNotEmpty &&
          posterKind != null &&
          posterKind != 'url')
        'poster_kind': posterKind,
      if (caption != null) 'caption': caption,
      if (referer != null && referer.isNotEmpty) 'referer': referer,
    },
  );

  /// An attached file stored in the app (studio_books/),
  /// opened in an external viewer. [title] is the user's
  /// label; [storedName] is the stored file name.
  factory JournalBlock.file({
    required String title,
    required String storedName,
    String? caption,
  }) => JournalBlock(
    type: JournalBlockType.file,
    data: {
      'title': title,
      'stored_name': storedName,
      if (caption != null && caption.isNotEmpty) 'caption': caption,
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

  /// Linked runs for a text/heading block. Falls back to one
  /// plain run when no span payload was stored.
  List<JournalTextSpan> get textSpans {
    final List<JournalTextSpan> spans = journalTextSpansFromJson(data['spans']);
    if (spans.isNotEmpty) return spans;
    return text.isEmpty ? const [] : [JournalTextSpan(text: text)];
  }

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

  /// Linked runs per table cell, aligned with [tableRows] when
  /// present. Missing/malformed cells fall back to plain text.
  List<List<List<JournalTextSpan>>> get tableCellSpans {
    final List<List<String>> rows = tableRows;
    final Object? raw = data['cellSpans'];
    if (raw is! List) {
      return [
        for (final List<String> row in rows)
          [
            for (final String cell in row)
              [if (cell.isNotEmpty) JournalTextSpan(text: cell)],
          ],
      ];
    }
    return [
      for (int r = 0; r < rows.length; r++)
        [
          for (int c = 0; c < rows[r].length; c++)
            () {
              if (r < raw.length && raw[r] is List) {
                final List<dynamic> rawRow = raw[r] as List<dynamic>;
                if (c < rawRow.length) {
                  final List<JournalTextSpan> spans = journalTextSpansFromJson(
                    rawRow[c],
                  );
                  if (spans.isNotEmpty) return spans;
                }
              }
              final String cell = rows[r][c];
              return cell.isEmpty
                  ? const <JournalTextSpan>[]
                  : [JournalTextSpan(text: cell)];
            }(),
        ],
    ];
  }

  /// Element blocks per table cell (§143), aligned with
  /// [tableRows]: image, post, character, link and the other
  /// block kinds a cell can carry besides its text. Missing or
  /// malformed cells read as no elements; nested tables are
  /// dropped.
  List<List<List<JournalBlock>>> get tableCellBlocks {
    final List<List<String>> rows = tableRows;
    final Object? raw = data['cellBlocks'];
    return [
      for (int r = 0; r < rows.length; r++)
        [
          for (int c = 0; c < rows[r].length; c++)
            if (raw is List && r < raw.length && raw[r] is List)
              () {
                final List<dynamic> rawRow = raw[r] as List<dynamic>;
                if (c >= rawRow.length || rawRow[c] is! List) {
                  return const <JournalBlock>[];
                }
                return (rawRow[c] as List<dynamic>)
                    .whereType<Map<String, dynamic>>()
                    .map(JournalBlock.fromJson)
                    .where((block) => block.type != JournalBlockType.table)
                    .toList();
              }()
            else
              const <JournalBlock>[],
        ],
    ];
  }

  /// The kind of an image block (`'file'` / `'url'` / `'post'`).
  String get imageKind => data['kind'] as String? ?? 'url';

  /// The file name / URL / post link of an image block.
  String get imageValue => data['value'] as String? ?? '';

  /// The caption of an image block, if any.
  String? get imageCaption => data['caption'] as String?;

  /// Linked caption runs, falling back to the plain caption.
  List<JournalTextSpan> get imageCaptionSpans {
    final List<JournalTextSpan> spans = journalTextSpansFromJson(
      data['captionSpans'],
    );
    if (spans.isNotEmpty) return spans;
    final String? caption = imageCaption;
    return caption == null || caption.isEmpty
        ? const []
        : [JournalTextSpan(text: caption)];
  }

  int? get imageWidth => (data['width'] as num?)?.toInt();
  int? get imageHeight => (data['height'] as num?)?.toInt();
  String? get imageReferer => data['referer'] as String?;

  /// Every element of a grid block (§166), each with its own
  /// type; pre-§166 entries have no type and are images.
  List<JournalBlock> get gridElements {
    final Object? raw = data['images'];
    if (raw is! List) return const [];
    return raw.whereType<Map<String, dynamic>>().map((entry) {
      final JournalBlockType type = JournalBlockType.values.firstWhere(
        (candidate) => candidate.name == entry['type'],
        orElse: () => JournalBlockType.image,
      );
      return JournalBlock(type: type, data: entry);
    }).toList();
  }

  /// Only the image elements of a grid block.
  List<JournalBlock> get gridImages => gridElements
      .where((block) => block.type == JournalBlockType.image)
      .toList();

  String get fileTitle => data['title'] as String? ?? 'File';
  String get fileStoredName => data['stored_name'] as String? ?? '';

  String? get videoUrl => data['url'] as String?;
  String? get videoPoster => data['poster'] as String?;
  String? get videoCaption => data['caption'] as String?;
  String? get videoReferer => data['referer'] as String?;

  /// Media source kind of a video/music block: `'url'`,
  /// `'post'` or `'file'` (§143).
  String get mediaKind => data['kind'] as String? ?? 'url';

  /// Hover cover kind of a video/music block (NoteImage kinds).
  String get mediaPosterKind => data['poster_kind'] as String? ?? 'url';

  String? get musicTitle => data['title'] as String?;

  List<JournalTextSpan> get videoCaptionSpans {
    final List<JournalTextSpan> spans = journalTextSpansFromJson(
      data['captionSpans'],
    );
    if (spans.isNotEmpty) return spans;
    final String? caption = videoCaption;
    return caption == null || caption.isEmpty
        ? const []
        : [JournalTextSpan(text: caption)];
  }

  /// The gallery character id of a character block, if any.
  int? get characterId => data['character_id'] as int?;

  /// The post URL of a post block, if any.
  String? get postUrl => data['url'] as String?;

  /// The studio reference id of a reference block, if any.
  int? get referenceId => data['reference_id'] as int?;

  /// The lore entry id of a context block, if any.
  int? get loreEntryId => data['lore_entry_id'] as int?;
  String? get folderId => data['folder_id'] as String?;
  String? get folderSection => data['section'] as String?;
  String? get comicId => data['comic_id'] as String?;
  String? get comicScope => data['scope'] as String?;

  /// Row id of a Creator-item block (material / template /
  /// work / manual, §164).
  int? get creatorItemId => (data['item_id'] as num?)?.toInt();

  /// Caption of a linked-element block (§164 folder / comic /
  /// Creator item; §166 every other linked type).
  String? get blockCaption => data['caption'] as String?;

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
