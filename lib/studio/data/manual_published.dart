import 'package:e1547/studio/data/medium.dart';
import 'package:e1547/studio/data/published.dart';

/// One published work recorded by hand on the Commissions /
/// Artworks / Art Trades / Fan Arts pages — a post the app did not
/// find through the uploader search (a post on another account, an
/// old post, or a local file with no source at all).
///
/// [host] is the bare host the post belongs to
/// (`derpibooru.org`, `e621.net`, `furaffinity.net`, …) and
/// [postId] the post's id there; both are empty/null for a local
/// file only ([localFile] is the file name in the app support
/// directory's `studio_manual/` folder, [url] is '' then).
/// [thumbnailUrl] is the post's thumbnail, when the entry came
/// from a post URL.
///
/// Stored locally in the app's Drift database
/// (`studio_manual_published_table`, raw SQL — no generated table
/// code; see StudioRepository).
class ManualPublishedWork {
  ManualPublishedWork({
    this.id,
    this.host = '',
    this.postId,
    this.kind = PublishedWorkKind.artwork,
    this.nsfw = false,
    this.medium,
    this.title = '',
    this.url = '',
    this.thumbnailUrl,
    this.localFile,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  /// Builds a manual entry from a `studio_manual_published_table`
  /// row (`QueryRow.data`).
  factory ManualPublishedWork.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return ManualPublishedWork(
      id: row['id'] as int?,
      host: row['host'] as String? ?? '',
      postId: row['post_id'] as int?,
      kind:
          PublishedWorkKind.fromName(row['kind'] as String?) ??
          PublishedWorkKind.artwork,
      nsfw: row['nsfw'] == 1 || row['nsfw'] == true,
      medium: StudioMedium.fromName(row['medium'] as String?),
      title: row['title'] as String? ?? '',
      url: row['url'] as String? ?? '',
      thumbnailUrl: row['thumbnail_url'] as String?,
      localFile: row['local_file'] as String?,
      createdAt: parseDate(row['created_at']),
    );
  }

  factory ManualPublishedWork.fromJson(Map<String, dynamic> json) =>
      ManualPublishedWork.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  /// Bare host of the post, or '' for a local file only.
  final String host;

  /// Post id on [host], or null for a local file only.
  final int? postId;

  final PublishedWorkKind kind;

  /// NSFW flag for the portfolio pages (see
  /// `Settings.hideNsfwPublished`): the manual entry carries no
  /// post rating to derive it from, so the flag is set by hand at
  /// add time and edited from the tile menu. Rows written before
  /// schema v14 have no column and read as false.
  final bool nsfw;

  /// The medium the work was made in (see [StudioMedium]), or
  /// null when unset — picked in the add dialog (optional) and
  /// edited from the tile menu. Rows written before schema v15
  /// have no column and read as null (unset).
  final StudioMedium? medium;

  final String title;

  /// Post URL, or '' for a local file only.
  final String url;

  final String? thumbnailUrl;

  /// File name in the `studio_manual/` folder, if any.
  final String? localFile;

  final DateTime createdAt;

  /// True when this entry is a local file with no source post.
  bool get isLocalFile => host.isEmpty && postId == null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'host': host,
    'post_id': postId,
    'kind': kind.name,
    'nsfw': nsfw ? 1 : 0,
    'medium': medium?.name,
    'title': title,
    'url': url,
    'thumbnail_url': thumbnailUrl,
    'local_file': localFile,
    'created_at': createdAt.toIso8601String(),
  };

  ManualPublishedWork copyWith({
    int? id,
    String? host,
    int? postId,
    PublishedWorkKind? kind,
    bool? nsfw,
    StudioMedium? medium,
    String? title,
    String? url,
    String? thumbnailUrl,
    String? localFile,
    DateTime? createdAt,

    /// Clears [medium] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearMedium = false,
  }) => ManualPublishedWork(
    id: id ?? this.id,
    host: host ?? this.host,
    postId: postId ?? this.postId,
    kind: kind ?? this.kind,
    nsfw: nsfw ?? this.nsfw,
    medium: clearMedium ? null : (medium ?? this.medium),
    title: title ?? this.title,
    url: url ?? this.url,
    thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    localFile: localFile ?? this.localFile,
    createdAt: createdAt ?? this.createdAt,
  );
}
