import 'package:e1547/studio/data/published.dart';

/// One published post linked to a request or a project — the
/// record of where a finished work ended up.
///
/// [host] is the bare host the post belongs to and [postId] the
/// post's id there; [url] is the post's canonical URL. Unlike a
/// [PublishedWorkMark], a link belongs to a work ([workId]) and
/// carries its own [title], so the work's detail page can list
/// where it was published even when the post is not on the
/// active source.
///
/// Stored locally in the app's Drift database
/// (`studio_work_links_table`, raw SQL — no generated table code;
/// see StudioRepository).
class StudioWorkLink {
  StudioWorkLink({
    this.id,
    required this.workId,
    this.host = '',
    this.postId,
    this.url = '',
    this.title = '',
    this.kind = PublishedWorkKind.artwork,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  /// Builds a link from a `studio_work_links_table` row
  /// (`QueryRow.data`).
  factory StudioWorkLink.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return StudioWorkLink(
      id: row['id'] as int?,
      workId: row['work_id'] as int? ?? 0,
      host: row['host'] as String? ?? '',
      postId: row['post_id'] as int?,
      url: row['url'] as String? ?? '',
      title: row['title'] as String? ?? '',
      kind:
          PublishedWorkKind.fromName(row['kind'] as String?) ??
          PublishedWorkKind.artwork,
      createdAt: parseDate(row['created_at']),
    );
  }

  factory StudioWorkLink.fromJson(Map<String, dynamic> json) =>
      StudioWorkLink.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  /// The request or project this link belongs to.
  final int workId;

  /// Bare host of the post.
  final String host;

  /// Post id on [host], if known.
  final int? postId;

  /// Canonical post URL.
  final String url;

  final String title;

  final PublishedWorkKind kind;

  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'work_id': workId,
    'host': host,
    'post_id': postId,
    'url': url,
    'title': title,
    'kind': kind.name,
    'created_at': createdAt.toIso8601String(),
  };

  StudioWorkLink copyWith({
    int? id,
    int? workId,
    String? host,
    int? postId,
    String? url,
    String? title,
    PublishedWorkKind? kind,
    DateTime? createdAt,
  }) => StudioWorkLink(
    id: id ?? this.id,
    workId: workId ?? this.workId,
    host: host ?? this.host,
    postId: postId ?? this.postId,
    url: url ?? this.url,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    createdAt: createdAt ?? this.createdAt,
  );
}
