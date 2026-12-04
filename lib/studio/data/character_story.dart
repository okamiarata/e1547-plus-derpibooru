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

    return CharacterStory(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      synopsis: row['synopsis'] as String? ?? '',
      finished: (row['finished'] as int? ?? 0) != 0,
      nsfw: (row['nsfw'] as int? ?? 0) != 0,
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

  final DateTime createdAt;

  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'synopsis': synopsis,
    'finished': finished ? 1 : 0,
    'nsfw': nsfw ? 1 : 0,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  CharacterStory copyWith({
    int? id,
    String? title,
    String? synopsis,
    bool? finished,
    bool? nsfw,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => CharacterStory(
    id: id ?? this.id,
    title: title ?? this.title,
    synopsis: synopsis ?? this.synopsis,
    finished: finished ?? this.finished,
    nsfw: nsfw ?? this.nsfw,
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
class CharacterChapter {
  CharacterChapter({
    this.id,
    required this.storyId,
    required this.title,
    this.body = '',
    this.position = 0,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a chapter from a `character_chapters_table` row
  /// (`QueryRow.data`).
  factory CharacterChapter.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return CharacterChapter(
      id: row['id'] as int?,
      storyId: row['story_id'] as int? ?? 0,
      title: row['title'] as String? ?? '',
      body: row['body'] as String? ?? '',
      position: row['position'] as int? ?? 0,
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

  final int position;

  final DateTime createdAt;

  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'story_id': storyId,
    'title': title,
    'body': body,
    'position': position,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  CharacterChapter copyWith({
    int? id,
    int? storyId,
    String? title,
    String? body,
    int? position,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => CharacterChapter(
    id: id ?? this.id,
    storyId: storyId ?? this.storyId,
    title: title ?? this.title,
    body: body ?? this.body,
    position: position ?? this.position,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
