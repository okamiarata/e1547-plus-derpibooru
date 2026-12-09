import 'dart:convert';

/// One saved mark on a feed item or a journal entry (round 25):
/// the like, the quick-save flags and the manual Edit data.
///
/// Stored locally in the app's Drift database (`feed_marks`, raw
/// SQL — no generated table code; see StudioRepository). [key] is
/// the feed item's link URL, or `'journal:<id>'` for a journal
/// entry — one row per item, so a favorite/watch-later/read mark
/// survives the feed refreshing. [title], [feedTitle] and
/// [imageUrl] are the snapshot the Favorites / Watch Later /
/// History pages render from after the feed refreshes (the live
/// feed may no longer carry the item).
///
/// Part C adds the offline download: [saved] marks a downloaded
/// item and [content] carries its snapshot — the feed item's HTML
/// body, or a wiki article's blocks JSON.
/// A downloaded item keeps its row even with no flag, tag or
/// note, so [saved] does NOT count toward [isEmpty]; the reader
/// renders the stored content when the live fetch fails.
class FeedMark {
  FeedMark({
    required this.key,
    this.favorite = false,
    this.watchLater = false,
    this.read = false,
    this.saved = false,
    this.nsfw = false,
    this.content,
    this.customTags = const [],
    this.notes = '',
    this.title,
    this.feedTitle,
    this.imageUrl,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? _epoch;

  /// Builds a mark from a `feed_marks` row (`QueryRow.data`).
  factory FeedMark.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    List<String> tags = [];
    final Object? rawTags = row['custom_tags'];
    if (rawTags is String && rawTags.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawTags);
        if (decoded is List) {
          tags = decoded.map((tag) => tag.toString()).toList();
        }
      } on FormatException {
        tags = [];
      }
    }

    return FeedMark(
      key: row['key'] as String? ?? '',
      favorite: (row['favorite'] as int? ?? 0) != 0,
      watchLater: (row['watch_later'] as int? ?? 0) != 0,
      read: (row['read'] as int? ?? 0) != 0,
      saved: (row['saved'] as int? ?? 0) != 0,
      nsfw: (row['nsfw'] as int? ?? 0) != 0,
      content: row['content'] as String?,
      customTags: tags,
      notes: row['notes'] as String? ?? '',
      title: row['title'] as String?,
      feedTitle: row['feed_title'] as String?,
      imageUrl: row['image_url'] as String?,
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory FeedMark.fromJson(Map<String, dynamic> json) =>
      FeedMark.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  /// The feed item's link URL, or `'journal:<id>'` for a journal
  /// entry. The table's primary key.
  final String key;

  /// True when the item was liked (the heart button).
  final bool favorite;

  /// True when the item was flagged Watch Later.
  final bool watchLater;

  /// True when the item was marked as read (Feeds History).
  final bool read;

  /// True when the item was downloaded for offline reading
  /// (the "+" menu's Download): the row survives even with no
  /// other flag, tag or note (see [isEmpty]), and [content]
  /// carries the snapshot the reader renders offline.
  final bool saved;

  /// Manual local NSFW mark on this article/item.
  final bool nsfw;

  /// The downloaded snapshot: a feed item's HTML body, or a
  /// wiki article's blocks JSON. Null when nothing was
  /// downloaded (or when the download stored no content).
  final String? content;

  /// The manual tags from the Edit dialog — the Feeds search
  /// matches these, alongside the title and notes.
  final List<String> customTags;

  /// The manual note from the Edit dialog — shown at the bottom
  /// of the feed card and matched by the Feeds search.
  final String notes;

  /// Snapshot of the item's title (for Favorites / Watch Later /
  /// History after the feed refreshes).
  final String? title;

  /// Snapshot of the feed's title.
  final String? feedTitle;

  /// Snapshot of the item's image URL.
  final String? imageUrl;

  final DateTime updatedAt;

  /// True when the mark carries nothing anymore (no flag, no
  /// tags, no notes) — the repository deletes such rows instead
  /// of keeping an empty mark. A download does NOT count: a
  /// downloaded item keeps its row (and its [content]) even
  /// with no flag, tag or note.
  bool get isEmpty =>
      !favorite &&
      !watchLater &&
      !read &&
      !saved &&
      !nsfw &&
      customTags.isEmpty &&
      notes.isEmpty;

  /// The journal id this mark belongs to, when [key] is a
  /// journal key (`'journal:<id>'`); null for feed items.
  int? get journalId {
    if (!key.startsWith('journal:')) return null;
    return int.tryParse(key.substring('journal:'.length));
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    'favorite': favorite ? 1 : 0,
    'watch_later': watchLater ? 1 : 0,
    'read': read ? 1 : 0,
    'saved': saved ? 1 : 0,
    'nsfw': nsfw ? 1 : 0,
    'content': content,
    'custom_tags': jsonEncode(customTags),
    'notes': notes,
    'title': title,
    'feed_title': feedTitle,
    'image_url': imageUrl,
    'updated_at': updatedAt.toIso8601String(),
  };

  FeedMark copyWith({
    String? key,
    bool? favorite,
    bool? watchLater,
    bool? read,
    bool? saved,
    bool? nsfw,
    String? content,
    // True clears [content] (an un-download drops the stored
    // snapshot): `copyWith(content: null)` alone cannot, since
    // null means "keep the old value" for every other field.
    bool clearContent = false,
    List<String>? customTags,
    String? notes,
    String? title,
    String? feedTitle,
    String? imageUrl,
    DateTime? updatedAt,
  }) => FeedMark(
    key: key ?? this.key,
    favorite: favorite ?? this.favorite,
    watchLater: watchLater ?? this.watchLater,
    read: read ?? this.read,
    saved: saved ?? this.saved,
    nsfw: nsfw ?? this.nsfw,
    content: clearContent ? null : (content ?? this.content),
    customTags: customTags ?? this.customTags,
    notes: notes ?? this.notes,
    title: title ?? this.title,
    feedTitle: feedTitle ?? this.feedTitle,
    imageUrl: imageUrl ?? this.imageUrl,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
