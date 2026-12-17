import 'package:e1547/post/data/post.dart';
import 'package:e1547/studio/data/custom_category.dart';
import 'package:e1547/studio/data/medium.dart';

/// What a published post is marked as in Creator: one of the
/// built-in categories, or a user-created category whose label/icon
/// travel in the encoded stored name. An unmarked post has no row
/// at all — the mark lives only in the local database.
class PublishedWorkKind {
  const PublishedWorkKind._(this.name, this.label, {this.custom});

  factory PublishedWorkKind.custom(CustomCategoryDefinition definition) =>
      PublishedWorkKind._(
        definition.encodedName,
        definition.label,
        custom: definition,
      );

  static const PublishedWorkKind commission = PublishedWorkKind._(
    'commission',
    'Commission',
  );
  static const PublishedWorkKind artwork = PublishedWorkKind._(
    'artwork',
    'Artwork',
  );
  static const PublishedWorkKind artTrade = PublishedWorkKind._(
    'artTrade',
    'Art Trade',
  );
  static const PublishedWorkKind fanArt = PublishedWorkKind._(
    'fanArt',
    'Fan Art',
  );
  static const PublishedWorkKind ych = PublishedWorkKind._('ych', 'YCH');

  // §190 (Okami 2026-12-12): more Creator sections.
  static const PublishedWorkKind musicVideo = PublishedWorkKind._(
    'musicVideo',
    'Music / Video',
  );
  static const PublishedWorkKind writing = PublishedWorkKind._(
    'writing',
    'Writing',
  );
  static const PublishedWorkKind crafting = PublishedWorkKind._(
    'crafting',
    'Crafting',
  );
  static const PublishedWorkKind photography = PublishedWorkKind._(
    'photography',
    'Photography',
  );
  static const PublishedWorkKind mixedMediaOthers = PublishedWorkKind._(
    'mixedMediaOthers',
    'Mixed Media / Others',
  );

  static const List<PublishedWorkKind> values = [
    commission,
    artwork,
    artTrade,
    fanArt,
    ych,
    musicVideo,
    writing,
    crafting,
    photography,
    mixedMediaOthers,
  ];

  final String name;
  final String label;
  final CustomCategoryDefinition? custom;

  bool get isCustom => custom != null;

  static PublishedWorkKind? fromName(String? name) {
    for (final PublishedWorkKind kind in values) {
      if (kind.name == name) return kind;
    }
    final CustomCategoryDefinition? custom = parseCustomCategoryName(name);
    return custom == null ? null : PublishedWorkKind.custom(custom);
  }

  @override
  bool operator ==(Object other) =>
      other is PublishedWorkKind && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// The title stored for a manually added post when the post could
/// not be resolved to a description.
String manualPublishedFallbackTitle({
  required String host,
  required int postId,
}) => 'Post #$postId on $host';

/// The title for a manually added post from its [description]:
/// the first non-empty line, trimmed and cut to 80 characters, or
/// the fallback title when the description is empty.
String manualTitleFromDescription(
  String description, {
  required String host,
  required int postId,
}) {
  for (final String line in description.split('\n')) {
    // §648: BBCode wrappers ([/quote], [b]…) are not title.
    final String trimmed = line
        .replaceAll(RegExp(r'\[/?[a-zA-Z][^\]]*\]'), '')
        .trim();
    if (trimmed.isEmpty) continue;
    if (trimmed.length <= 80) return trimmed;
    return '${trimmed.substring(0, 79)}…';
  }
  return manualPublishedFallbackTitle(host: host, postId: postId);
}

/// Whether a detected post is NSFW: the stored mark's flag wins
/// when a mark exists (an explicit user override beats the
/// derived value); with no mark, the post's rating decides
/// (questionable / explicit = NSFW, safe = SFW). The rating is
/// available on every source — e621's `rating` field, Philomena's
/// rating tags (`explicit` / `questionable` / `suggestive`), and
/// FurAffinity's content rating — all mapped onto [Rating] by the
/// post parsers.
bool effectivePublishedNsfw({
  PublishedWorkMark? mark,
  required Rating rating,
}) => mark?.nsfw ?? rating != Rating.s;

/// Whether a work whose NSFW state is [isNsfw] stays visible
/// when the portfolio's hide-NSFW switch ([hideNsfw],
/// `Settings.hideNsfwPublished`) is on: hiding only removes
/// NSFW works, SFW works always show.
bool publishedWorkShown({required bool hideNsfw, required bool isNsfw}) =>
    !hideNsfw || !isNsfw;

/// The local mark on one of the user's published posts.
///
/// [host] is the bare host the post belongs to
/// (`derpibooru.org`, `e621.net`, `furaffinity.net`, …) and
/// [postId] the post's id there — together they are the table's
/// primary key, so the same post id on two sources is two marks.
/// [nsfw] is the stored NSFW flag for the portfolio pages: it
/// overrides the rating-derived value (see
/// [effectivePublishedNsfw]) and defaults to false, so a mark
/// made before the flag existed reads as SFW. [medium] is the
/// medium the post was made in, or null when unset (see
/// [StudioMedium]) — the sources do not expose it reliably, so a
/// detected post starts unset and the user sets it from the tile
/// menu.
class PublishedWorkMark {
  PublishedWorkMark({
    required this.host,
    required this.postId,
    required this.kind,
    this.nsfw = false,
    this.medium,
    DateTime? markedAt,
  }) : markedAt = markedAt ?? _epoch;

  /// Builds a mark from a `studio_published_table` row
  /// (`QueryRow.data`).
  factory PublishedWorkMark.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return PublishedWorkMark(
      host: row['host'] as String? ?? '',
      postId: row['post_id'] as int? ?? 0,
      kind:
          PublishedWorkKind.fromName(row['kind'] as String?) ??
          PublishedWorkKind.artwork,
      nsfw: row['nsfw'] == 1 || row['nsfw'] == true,
      medium: StudioMedium.fromName(row['medium'] as String?),
      markedAt: parseDate(row['marked_at']),
    );
  }

  factory PublishedWorkMark.fromJson(Map<String, dynamic> json) =>
      PublishedWorkMark.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final String host;

  final int postId;

  final PublishedWorkKind kind;

  /// Stored NSFW flag (see the class doc). Rows written before
  /// schema v14 have no column and read as false.
  final bool nsfw;

  /// Stored medium (see the class doc). Rows written before
  /// schema v15 have no column and read as null (unset).
  final StudioMedium? medium;

  final DateTime markedAt;

  Map<String, dynamic> toJson() => {
    'host': host,
    'post_id': postId,
    'kind': kind.name,
    'nsfw': nsfw ? 1 : 0,
    'medium': medium?.name,
    'marked_at': markedAt.toIso8601String(),
  };

  PublishedWorkMark copyWith({
    String? host,
    int? postId,
    PublishedWorkKind? kind,
    bool? nsfw,
    StudioMedium? medium,
    DateTime? markedAt,

    /// Clears [medium] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearMedium = false,
  }) => PublishedWorkMark(
    host: host ?? this.host,
    postId: postId ?? this.postId,
    kind: kind ?? this.kind,
    nsfw: nsfw ?? this.nsfw,
    medium: clearMedium ? null : (medium ?? this.medium),
    markedAt: markedAt ?? this.markedAt,
  );
}
