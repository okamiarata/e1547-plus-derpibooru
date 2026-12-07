import 'dart:convert';

import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/note.dart';

/// Whether a story is a plain story or a fan fic. Fan fics can
/// cast mainstream characters too (the cast picker widens to
/// the mainstream type for them); plain stories cast the
/// user's own characters.
enum CharacterStoryKind {
  story('Story'),
  fanfic('Fan Fic');

  const CharacterStoryKind(this.label);

  final String label;

  static CharacterStoryKind fromName(String? name) =>
      CharacterStoryKind.values.firstWhere(
        (kind) => kind.name == name,
        orElse: () => CharacterStoryKind.story,
      );
}

/// A story written in Characters mode: a piece of writing that
/// continues by chapters, with a cast ("elenco") of characters
/// from the gallery.
///
/// Stored locally in the app's Drift database
/// (`character_stories_table`, raw SQL — no generated table
/// code; see CharacterRepository). Chapters live in
/// `character_chapters_table` ([CharacterChapter]); the cast is
/// a join in `character_story_cast_table` (one row per
/// story+character, unique on the pair — a character is either
/// in a story's cast or not).
class CharacterStory {
  CharacterStory({
    this.id,
    required this.title,
    this.synopsis = '',
    this.finished = false,
    this.nsfw = false,
    this.kind = CharacterStoryKind.story,
    this.cover,
    this.tags = const [],
    this.category = FeedCategory.general,
    this.author,
    this.authorUrl,
    this.source,
    this.sourceUrl,
    this.externalId,
    this.rating,
    this.wordCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a story from a `character_stories_table` row
  /// (`QueryRow.data`).
  factory CharacterStory.fromRow(Map<String, Object?> row) {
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

    NoteImage? cover;
    final Object? rawCover = row['cover'];
    if (rawCover is String && rawCover.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawCover);
        if (decoded is Map<String, dynamic>) {
          cover = NoteImage.fromJson(decoded);
        }
      } on FormatException {
        cover = null;
      }
    }

    return CharacterStory(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      synopsis: row['synopsis'] as String? ?? '',
      finished: (row['finished'] as int? ?? 0) != 0,
      nsfw: (row['nsfw'] as int? ?? 0) != 0,
      kind: CharacterStoryKind.fromName(row['kind'] as String?),
      cover: cover,
      tags: stringList(row['tags']),
      category: FeedCategory.fromName(row['category'] as String?),
      author: row['author'] as String?,
      authorUrl: row['author_url'] as String?,
      source: row['source'] as String?,
      sourceUrl: row['source_url'] as String?,
      externalId: row['external_id'] as String?,
      rating: row['rating'] as String?,
      wordCount: row['word_count'] as int?,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory CharacterStory.fromJson(Map<String, dynamic> json) =>
      CharacterStory.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String title;

  final String synopsis;

  /// True when the story is done; false while it is still being
  /// written.
  final bool finished;

  /// True when the story is NSFW: like published works, it is
  /// hidden from every stories list while Settings'
  /// `hideNsfwPublished` is on (see `publishedWorkShown`).
  final bool nsfw;

  /// Story or fan fic (see [CharacterStoryKind]). Rows written
  /// before schema v22 read as story.
  final CharacterStoryKind kind;

  /// The story's cover image (a file, URL or post link — see
  /// [NoteImage]), shown on the story card and the detail
  /// header. Rows written before schema v23 have no cover.
  final NoteImage? cover;

  /// The story's tags (the Feeds search matches them, like
  /// journal tags). Rows written before schema v23 read as no
  /// tags.
  final List<String> tags;

  /// The feed category the story appears under in Feeds (see
  /// [FeedCategory]) — picked when the story is created.
  /// Rows written before schema v23 read as general.
  final FeedCategory category;

  /// The original author, for an imported fanfic (schema v26).
  /// Null for a story written here.
  final String? author;

  /// The author's profile URL on the source site, when known.
  final String? authorUrl;

  /// The source an imported fanfic came from (`'fimfiction'`
  /// in phase 1 — see `fanfic.dart`). Null for a local story.
  final String? source;

  /// The story's canonical URL on the source site.
  final String? sourceUrl;

  /// The story's id on the source site: with [source] it
  /// identifies the import, so re-importing or updating never
  /// duplicates it.
  final String? externalId;

  /// The source's content rating text ("Everyone", "Teen",
  /// "Mature"), finer than the [nsfw] flag.
  final String? rating;

  /// The source's word count at import/update time.
  final int? wordCount;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// True when this is a fan fic (its cast may include
  /// mainstream characters).
  bool get isFanfic => kind == CharacterStoryKind.fanfic;

  /// True when this story was imported from a fanfic source
  /// and can be updated from it (new chapters).
  bool get isImportedFanfic => source != null && externalId != null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'synopsis': synopsis,
    'finished': finished ? 1 : 0,
    'nsfw': nsfw ? 1 : 0,
    'kind': kind.name,
    'cover': cover == null ? null : jsonEncode(cover!.toJson()),
    'tags': jsonEncode(tags),
    'category': category.name,
    'author': author,
    'author_url': authorUrl,
    'source': source,
    'source_url': sourceUrl,
    'external_id': externalId,
    'rating': rating,
    'word_count': wordCount,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  CharacterStory copyWith({
    int? id,
    String? title,
    String? synopsis,
    bool? finished,
    bool? nsfw,
    CharacterStoryKind? kind,
    NoteImage? cover,
    List<String>? tags,
    FeedCategory? category,
    String? author,
    String? authorUrl,
    String? source,
    String? sourceUrl,
    String? externalId,
    String? rating,
    int? wordCount,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [cover] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearCover = false,
  }) => CharacterStory(
    id: id ?? this.id,
    title: title ?? this.title,
    synopsis: synopsis ?? this.synopsis,
    finished: finished ?? this.finished,
    nsfw: nsfw ?? this.nsfw,
    kind: kind ?? this.kind,
    cover: clearCover ? null : (cover ?? this.cover),
    tags: tags ?? this.tags,
    category: category ?? this.category,
    author: author ?? this.author,
    authorUrl: authorUrl ?? this.authorUrl,
    source: source ?? this.source,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    externalId: externalId ?? this.externalId,
    rating: rating ?? this.rating,
    wordCount: wordCount ?? this.wordCount,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// One chapter of a [CharacterStory]: plain text with a title,
/// in reading order.
///
/// Stored locally in the app's Drift database
/// (`character_chapters_table`, raw SQL — no generated table
/// code; see CharacterRepository). [position] orders the
/// chapters inside their story (0 = first chapter); a new
/// chapter is appended at the end, and the story detail moves
/// chapters up or down by swapping positions.
///
/// Round 25: chapters are written with the same text/block
/// engine as Journals ([blocks] — see [JournalBlock]). [blocks]
/// is authoritative when non-empty; [body] stays as the plain
/// text and is kept in sync on save (the text blocks joined),
/// so old readers and search keep working. The v22 migration
/// converts each existing body into a single text block.
class CharacterChapter {
  CharacterChapter({
    this.id,
    required this.storyId,
    required this.title,
    this.body = '',
    this.blocks = const [],
    this.position = 0,
    this.cover,
    this.externalId,
    this.sourceUrl,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a chapter from a `character_chapters_table` row
  /// (`QueryRow.data`). [blocks] reads exactly what is stored —
  /// it is NOT synthesized from [body] here: a body edit saved
  /// through [CharacterChapter.copyWith] must round-trip, and a
  /// synthesized block would overwrite it on the next save (the
  /// repository treats non-empty blocks as authoritative). The
  /// v22 migration backfills stored blocks for old rows; for
  /// display, [displayBlocks] reads a body-only chapter as one
  /// text block.
  factory CharacterChapter.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    final String body = row['body'] as String? ?? '';
    final List<JournalBlock> blocks = journalBlocksFromJson(
      row['blocks'] as String?,
    );

    NoteImage? cover;
    final Object? rawCover = row['cover'];
    if (rawCover is String && rawCover.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawCover);
        if (decoded is Map<String, dynamic>) {
          cover = NoteImage.fromJson(decoded);
        }
      } on FormatException {
        cover = null;
      }
    }

    return CharacterChapter(
      id: row['id'] as int?,
      storyId: row['story_id'] as int? ?? 0,
      title: row['title'] as String? ?? '',
      body: body,
      blocks: blocks,
      position: row['position'] as int? ?? 0,
      cover: cover,
      externalId: row['external_id'] as String?,
      sourceUrl: row['source_url'] as String?,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory CharacterChapter.fromJson(Map<String, dynamic> json) =>
      CharacterChapter.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final int storyId;

  final String title;

  /// The chapter's plain text.
  final String body;

  /// The chapter's content as ordered [JournalBlock]s — the
  /// same text/block engine as Journals. Authoritative when
  /// non-empty; the repository keeps [body] in sync with the
  /// text blocks on save.
  final List<JournalBlock> blocks;

  final int position;

  /// The chapter's cover image (a file, URL or post link — see
  /// [NoteImage]), shown as a thumbnail in the chapter row and
  /// as the header of the chapter editor. Rows written before
  /// schema v23 have no cover.
  final NoteImage? cover;

  /// The chapter's id on the source site, for an imported
  /// fanfic chapter (schema v26): an update inserts only the
  /// remote chapters whose external id is not imported yet.
  /// Null for a chapter written here.
  final String? externalId;

  /// The chapter's reading URL on the source site.
  final String? sourceUrl;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// The chapter's plain text from its blocks (the text blocks
  /// joined) — what [body] is synced to on save when [blocks]
  /// is non-empty.
  String get blocksPlainText => blocks
      .where((block) => block.type == JournalBlockType.text)
      .map((block) => block.text)
      .join('\n\n');

  /// The blocks the editor renders: the stored [blocks] when
  /// there are any, else the [body] as one text block (a
  /// body-only chapter — written before schema v22, or never
  /// edited in the block editor). Read-only: saving still writes
  /// [blocks] as stored, so this never invents blocks on disk.
  List<JournalBlock> get displayBlocks {
    if (blocks.isNotEmpty) return blocks;
    if (body.isNotEmpty) return [JournalBlock.text(body)];
    return const [];
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'story_id': storyId,
    'title': title,
    'body': body,
    'blocks': journalBlocksToJson(blocks),
    'position': position,
    'cover': cover == null ? null : jsonEncode(cover!.toJson()),
    'external_id': externalId,
    'source_url': sourceUrl,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  CharacterChapter copyWith({
    int? id,
    int? storyId,
    String? title,
    String? body,
    List<JournalBlock>? blocks,
    int? position,
    NoteImage? cover,
    String? externalId,
    String? sourceUrl,
    DateTime? createdAt,
    DateTime? updatedAt,

    /// Clears [cover] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearCover = false,
  }) => CharacterChapter(
    id: id ?? this.id,
    storyId: storyId ?? this.storyId,
    title: title ?? this.title,
    body: body ?? this.body,
    blocks: blocks ?? this.blocks,
    position: position ?? this.position,
    cover: clearCover ? null : (cover ?? this.cover),
    externalId: externalId ?? this.externalId,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
