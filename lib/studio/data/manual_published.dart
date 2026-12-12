import 'dart:convert';

import 'package:e1547/studio/data/medium.dart';
import 'package:e1547/studio/data/note.dart';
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
/// Round 25 adds the metadata the manual editor asks for:
/// [tags], [description], [uploadDate] (defaults to today at add
/// time), the requester ([requesterName] free text or
/// [requesterContactId] — a Contact List id — shown only for
/// commission / art trade / fan art / YCH kinds), and
/// [publicationLinks] — every place the work was published, in
/// all categories; the single [url] stays as the primary post
/// URL. The depicted characters live in `depicted_characters`
/// plus the `manual_work_characters` join (see the depicted
/// character model and StudioRepository).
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
    this.tags = const [],
    this.description = '',
    this.uploadDate,
    this.requesterName,
    this.requesterContactId,
    this.publicationLinks = const [],
    this.contentType = 'image',
    this.cover,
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

    DateTime? parseDateOrNull(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value);
      }
      return null;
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
      tags: stringList(row['tags']),
      description: row['description'] as String? ?? '',
      uploadDate: parseDateOrNull(row['upload_date']),
      requesterName: row['requester_name'] as String?,
      requesterContactId: row['requester_contact_id'] as int?,
      publicationLinks: stringList(row['publication_links']),
      contentType: row['content_type'] as String? ?? 'image',
      cover: row['cover'] is String && (row['cover'] as String).isNotEmpty
          ? () {
              try {
                final Object? decoded = jsonDecode(row['cover'] as String);
                return decoded is Map<String, dynamic>
                    ? NoteImage.fromJson(decoded)
                    : null;
              } on FormatException {
                return null;
              }
            }()
          : null,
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

  /// The tags the manual editor asks for (required there).
  /// Rows written before schema v22 have no column and read as
  /// no tags.
  final List<String> tags;

  /// The description the manual editor asks for (required
  /// there). Rows written before schema v22 read as ''.
  final String description;

  /// When the work was uploaded (a calendar date — only the day
  /// matters); null when unset. The editor defaults it to today
  /// at add time. Rows written before schema v22 read as null.
  final DateTime? uploadDate;

  /// Who requested the work, as free text — the alternative to
  /// [requesterContactId] when the requester is not a contact.
  /// Only shown for commission / art trade / fan art / YCH
  /// kinds. Null when unset.
  final String? requesterName;

  /// Who requested the work, as a Contact List id — the
  /// alternative to [requesterName] when the requester was
  /// picked from the contacts. Null when unset.
  final int? requesterContactId;

  /// Every place the work was published (post URLs, all
  /// categories); [url] stays as the primary post URL. Rows
  /// written before schema v22 read as no links.
  final List<String> publicationLinks;

  /// Content type (§143): `'image'`, `'video'`, `'music'` or
  /// `'writing'` — every Creator section accepts all four.
  /// Rows before schema v35 read as image.
  final String contentType;

  /// Hover cover (§143), configurable in the editor or
  /// detected from the post/page; null falls back to the
  /// thumbnail / type icon.
  final NoteImage? cover;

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
    'tags': jsonEncode(tags),
    'description': description,
    'upload_date': uploadDate?.toIso8601String(),
    'requester_name': requesterName,
    'requester_contact_id': requesterContactId,
    'publication_links': jsonEncode(publicationLinks),
    'content_type': contentType,
    'cover': cover == null ? null : jsonEncode(cover!.toJson()),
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
    List<String>? tags,
    String? description,
    DateTime? uploadDate,
    String? requesterName,
    int? requesterContactId,
    List<String>? publicationLinks,
    String? contentType,
    NoteImage? cover,
    bool clearCover = false,
    DateTime? createdAt,

    /// Clears [medium] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearMedium = false,

    /// Clears [thumbnailUrl].
    bool clearThumbnailUrl = false,

    /// Clears [localFile].
    bool clearLocalFile = false,

    /// Clears [uploadDate].
    bool clearUploadDate = false,

    /// Clears [requesterName].
    bool clearRequesterName = false,

    /// Clears [requesterContactId].
    bool clearRequesterContactId = false,
  }) => ManualPublishedWork(
    id: id ?? this.id,
    host: host ?? this.host,
    postId: postId ?? this.postId,
    kind: kind ?? this.kind,
    nsfw: nsfw ?? this.nsfw,
    medium: clearMedium ? null : (medium ?? this.medium),
    title: title ?? this.title,
    url: url ?? this.url,
    thumbnailUrl: clearThumbnailUrl
        ? null
        : (thumbnailUrl ?? this.thumbnailUrl),
    localFile: clearLocalFile ? null : (localFile ?? this.localFile),
    tags: tags ?? this.tags,
    description: description ?? this.description,
    uploadDate: clearUploadDate ? null : (uploadDate ?? this.uploadDate),
    requesterName: clearRequesterName
        ? null
        : (requesterName ?? this.requesterName),
    requesterContactId: clearRequesterContactId
        ? null
        : (requesterContactId ?? this.requesterContactId),
    publicationLinks: publicationLinks ?? this.publicationLinks,
    contentType: contentType ?? this.contentType,
    cover: clearCover ? null : (cover ?? this.cover),
    createdAt: createdAt ?? this.createdAt,
  );
}
