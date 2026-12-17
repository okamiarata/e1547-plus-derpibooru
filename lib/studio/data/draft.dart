import 'dart:convert';

/// One upload saved for later (Save button) or scheduled
/// (Schedule button) on the Upload page.
///
/// [fileName] is the local file name in the app support
/// directory's `studio_drafts/` folder, or null when the file was
/// never picked or has since been lost — the draft keeps its
/// fields either way, so the upload can be re-attached.
/// [targetIds] are the identity ids to upload to; [workId] links
/// the draft to a finished work when it came from the Finished
/// page's Submit picker. [scheduledAt] is null for a plain draft;
/// a set value means the upload is scheduled for that time — the
/// Upload page surfaces it in a "Due" section (in-app only: the
/// draft stores the time, nothing runs in the background).
/// [rating] is the Philomena rating word (`safe` / `suggestive` /
/// `questionable` / `explicit`); the FA fields only apply when a
/// FurAffinity target is selected.
///
/// Stored locally in the app's Drift database
/// (`studio_drafts_table`, raw SQL — no generated table code; see
/// StudioRepository).
class UploadDraft {
  UploadDraft({
    this.id,
    required this.title,
    this.fileName,
    this.tags = const [],
    this.rating = 'safe',
    this.description = '',
    this.sources = const [],
    this.targetIds = const [],
    this.anonymous = false,
    this.faCategory = '',
    this.faTheme = '',
    this.faSpecies = '',
    this.faGender = '',
    this.faScrap = false,
    this.faLockComments = false,
    this.faFolderIds = const [],
    this.workId,
    this.scheduledAt,
    this.contentType = 'artwork',
    this.thumbnail = '',
    this.tagMode = 'all',
    this.perSourceTags = const {},
    this.multiUpload = false,
    this.multiItems = '',
    this.publishImmediately = true,
    this.applyRatingAll = true,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a draft from a `studio_drafts_table` row
  /// (`QueryRow.data`).
  factory UploadDraft.fromRow(Map<String, Object?> row) {
    List<String> stringList(Object? value) {
      if (value is String && value.isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(value);
          if (decoded is List) {
            return decoded.map((item) => item.toString()).toList();
          }
        } on FormatException {
          return [];
        }
      }
      return [];
    }

    List<int> intList(Object? value) {
      if (value is String && value.isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(value);
          if (decoded is List) {
            return decoded
                .map((item) => int.tryParse(item.toString()))
                .whereType<int>()
                .toList();
          }
        } on FormatException {
          return [];
        }
      }
      return [];
    }

    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return UploadDraft(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      fileName: row['file_name'] as String?,
      tags: stringList(row['tags']),
      rating: row['rating'] as String? ?? 'safe',
      description: row['description'] as String? ?? '',
      sources: stringList(row['sources']),
      targetIds: intList(row['target_ids']),
      anonymous: (row['anonymous'] as int? ?? 0) != 0,
      faCategory: row['fa_category'] as String? ?? '',
      faTheme: row['fa_theme'] as String? ?? '',
      faSpecies: row['fa_species'] as String? ?? '',
      faGender: row['fa_gender'] as String? ?? '',
      faScrap: (row['fa_scrap'] as int? ?? 0) != 0,
      faLockComments: (row['fa_lock_comments'] as int? ?? 0) != 0,
      faFolderIds: stringList(row['fa_folder_ids']),
      workId: row['work_id'] as int?,
      scheduledAt: _parseDateOrNull(row['scheduled_at']),
      contentType: row['content_type'] as String? ?? 'artwork',
      thumbnail: row['thumbnail'] as String? ?? '',
      tagMode: row['tag_mode'] as String? ?? 'all',
      perSourceTags: _stringMap(row['per_source_tags']),
      multiUpload: (row['multi_upload'] as int? ?? 0) != 0,
      multiItems: row['multi_items'] as String? ?? '',
      publishImmediately: (row['publish_immediately'] as int? ?? 1) != 0,
      applyRatingAll: (row['apply_rating_all'] as int? ?? 1) != 0,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  static Map<String, String> _stringMap(Object? value) {
    if (value is String && value.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(value);
        if (decoded is Map) {
          return decoded.map(
            (key, item) => MapEntry(key.toString(), item.toString()),
          );
        }
      } on FormatException {
        return const {};
      }
    }
    return const {};
  }

  factory UploadDraft.fromJson(Map<String, dynamic> json) =>
      UploadDraft.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  static DateTime? _parseDateOrNull(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  final int? id;

  /// FurAffinity title / file name.
  final String title;

  /// Local file name in the `studio_drafts/` folder, if any.
  final String? fileName;

  final List<String> tags;

  /// Philomena rating word: safe/suggestive/questionable/explicit.
  final String rating;

  final String description;

  final List<String> sources;

  /// Identity ids to upload to.
  final List<int> targetIds;

  final bool anonymous;

  final String faCategory;

  final String faTheme;

  final String faSpecies;

  final String faGender;

  final bool faScrap;

  final bool faLockComments;

  final List<String> faFolderIds;

  /// Linked finished work, if the draft came from the Submit picker.
  final int? workId;

  /// When to upload, or null for a plain (unscheduled) draft.
  final DateTime? scheduledAt;

  /// §640: Submit content type name (artwork/video/music/
  /// writing/animation/comic).
  final String contentType;

  /// §640: chosen thumbnail as NoteImage JSON (file/URL/post),
  /// empty when the file's own image/frame is the preview.
  final String thumbnail;

  /// §640: 'all' (shared tags) or 'perSource'.
  final String tagMode;

  /// §640: per-source tag text by identity id (as string).
  final Map<String, String> perSourceTags;

  /// §642: multi-upload/series on, its items as JSON (each
  /// with stored file name, title, description, tags, type,
  /// age, thumbnail), publish-immediately and
  /// apply-rating-to-all (SoFurry multi options).
  final bool multiUpload;
  final String multiItems;
  final bool publishImmediately;
  final bool applyRatingAll;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// True when this draft is scheduled (not just saved).
  bool get isScheduled => scheduledAt != null;

  /// True when the scheduled time has come.
  bool get isDue {
    final DateTime? scheduled = scheduledAt;
    return scheduled != null && !scheduled.isAfter(DateTime.now());
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'file_name': fileName,
    'tags': jsonEncode(tags),
    'rating': rating,
    'description': description,
    'sources': jsonEncode(sources),
    'target_ids': jsonEncode(targetIds),
    'anonymous': anonymous ? 1 : 0,
    'fa_category': faCategory,
    'fa_theme': faTheme,
    'fa_species': faSpecies,
    'fa_gender': faGender,
    'fa_scrap': faScrap ? 1 : 0,
    'fa_lock_comments': faLockComments ? 1 : 0,
    'fa_folder_ids': jsonEncode(faFolderIds),
    'work_id': workId,
    'scheduled_at': scheduledAt?.toIso8601String(),
    'content_type': contentType,
    'thumbnail': thumbnail,
    'tag_mode': tagMode,
    'per_source_tags': jsonEncode(perSourceTags),
    'multi_upload': multiUpload ? 1 : 0,
    'multi_items': multiItems,
    'publish_immediately': publishImmediately ? 1 : 0,
    'apply_rating_all': applyRatingAll ? 1 : 0,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  UploadDraft copyWith({
    int? id,
    String? title,
    String? fileName,
    List<String>? tags,
    String? rating,
    String? description,
    List<String>? sources,
    List<int>? targetIds,
    bool? anonymous,
    String? faCategory,
    String? faTheme,
    String? faSpecies,
    String? faGender,
    bool? faScrap,
    bool? faLockComments,
    List<String>? faFolderIds,
    int? workId,
    DateTime? scheduledAt,
    String? contentType,
    String? thumbnail,
    String? tagMode,
    Map<String, String>? perSourceTags,
    bool? multiUpload,
    String? multiItems,
    bool? publishImmediately,
    bool? applyRatingAll,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => UploadDraft(
    id: id ?? this.id,
    title: title ?? this.title,
    fileName: fileName ?? this.fileName,
    tags: tags ?? this.tags,
    rating: rating ?? this.rating,
    description: description ?? this.description,
    sources: sources ?? this.sources,
    targetIds: targetIds ?? this.targetIds,
    anonymous: anonymous ?? this.anonymous,
    faCategory: faCategory ?? this.faCategory,
    faTheme: faTheme ?? this.faTheme,
    faSpecies: faSpecies ?? this.faSpecies,
    faGender: faGender ?? this.faGender,
    faScrap: faScrap ?? this.faScrap,
    faLockComments: faLockComments ?? this.faLockComments,
    faFolderIds: faFolderIds ?? this.faFolderIds,
    workId: workId ?? this.workId,
    scheduledAt: scheduledAt ?? this.scheduledAt,
    contentType: contentType ?? this.contentType,
    thumbnail: thumbnail ?? this.thumbnail,
    tagMode: tagMode ?? this.tagMode,
    perSourceTags: perSourceTags ?? this.perSourceTags,
    multiUpload: multiUpload ?? this.multiUpload,
    multiItems: multiItems ?? this.multiItems,
    publishImmediately: publishImmediately ?? this.publishImmediately,
    applyRatingAll: applyRatingAll ?? this.applyRatingAll,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
