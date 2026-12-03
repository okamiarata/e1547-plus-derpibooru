/// What a published post is marked as on the Commissions / Artworks
/// pages: a commission, or a (non-commission) artwork. An unmarked
/// post has no row at all — the mark lives only in the local
/// database (`studio_published_table`, raw SQL; see
/// StudioRepository), never on the source.
enum PublishedWorkKind {
  commission('Commission'),
  artwork('Artwork');

  const PublishedWorkKind(this.label);

  final String label;

  static PublishedWorkKind? fromName(String? name) =>
      PublishedWorkKind.values.where((kind) => kind.name == name).firstOrNull;
}

/// The local mark on one of the user's published posts.
///
/// [host] is the bare host the post belongs to
/// (`derpibooru.org`, `e621.net`, `furaffinity.net`, …) and
/// [postId] the post's id there — together they are the table's
/// primary key, so the same post id on two sources is two marks.
class PublishedWorkMark {
  PublishedWorkMark({
    required this.host,
    required this.postId,
    required this.kind,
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
      markedAt: parseDate(row['marked_at']),
    );
  }

  factory PublishedWorkMark.fromJson(Map<String, dynamic> json) =>
      PublishedWorkMark.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final String host;

  final int postId;

  final PublishedWorkKind kind;

  final DateTime markedAt;

  Map<String, dynamic> toJson() => {
    'host': host,
    'post_id': postId,
    'kind': kind.name,
    'marked_at': markedAt.toIso8601String(),
  };
}
