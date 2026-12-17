import 'dart:convert';

import 'package:e1547/studio/data/medium.dart';

/// What a reference is: a file copied into the app, an image URL,
/// any other link (a post, a board, a document…), or a video.
enum StudioReferenceKind {
  file('File'),
  url('Image URL'),
  link('Link'),
  video('Video');

  const StudioReferenceKind(this.label);

  final String label;

  static StudioReferenceKind fromName(String? name) =>
      StudioReferenceKind.values.firstWhere(
        (kind) => kind.name == name,
        orElse: () => StudioReferenceKind.link,
      );
}

/// What a reference is filed under: the work it belongs to, a
/// tag, a free-text custom category, or one Creator element
/// (§409 — [StudioReference.categoryValue] is its item key).
enum StudioReferenceCategory {
  work('Work'),
  tag('Tag'),
  custom('Custom'),
  creator('Creator');

  const StudioReferenceCategory(this.label);

  final String label;

  static StudioReferenceCategory fromName(String? name) =>
      StudioReferenceCategory.values.firstWhere(
        (category) => category.name == name,
        orElse: () => StudioReferenceCategory.custom,
      );
}

/// One entry of the reference library.
///
/// A reference can be linked to a work item ([workId] — a request
/// or a project) or live unlinked in the library. `file`
/// references are files copied into the app support directory's
/// `studio_references/` folder — [path] is the file name there.
/// `url`, `link` and `video` references store the full URL in
/// [path]. [categoryType] files the reference under its work, a
/// tag ([categoryValue] is the tag string) or a free-text custom
/// category ([categoryValue] is the free text); for `work` the
/// value is '' and the work is [workId].
///
/// Stored locally in the app's Drift database
/// (`studio_references_table`, raw SQL — no generated table code;
/// see StudioRepository).
class StudioReference {
  StudioReference({
    this.id,
    required this.title,
    this.kind = StudioReferenceKind.link,
    this.path = '',
    this.note = '',
    this.medium,
    this.workId,
    this.categoryType = StudioReferenceCategory.work,
    this.categoryValue = '',
    this.thumbnailPath,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  /// Builds a reference from a `studio_references_table` row
  /// (`QueryRow.data`).
  factory StudioReference.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    final int? workId = row['work_id'] as int?;
    final String? rawCategory = row['category_type'] as String?;
    final StudioReferenceCategory categoryType =
        rawCategory != null && rawCategory.isNotEmpty
        ? StudioReferenceCategory.fromName(rawCategory)
        : (workId != null
              ? StudioReferenceCategory.work
              : StudioReferenceCategory.custom);

    return StudioReference(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      kind: StudioReferenceKind.fromName(row['kind'] as String?),
      path: row['path'] as String? ?? '',
      note: row['note'] as String? ?? '',
      medium: StudioMedium.fromName(row['medium'] as String?),
      workId: workId,
      categoryType: categoryType,
      categoryValue: row['category_value'] as String? ?? '',
      thumbnailPath: row['thumbnail_path'] as String?,
      createdAt: parseDate(row['created_at']),
    );
  }

  factory StudioReference.fromJson(Map<String, dynamic> json) =>
      StudioReference.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String title;

  final StudioReferenceKind kind;

  /// File name in the `studio_references/` folder, or the full URL.
  final String path;

  final String note;

  /// The medium the referenced work was made in (see
  /// [StudioMedium]) — the high-level category of the artwork,
  /// file or post this reference points at. Null when unset; set
  /// in the reference editor. Rows written before schema v15 have
  /// no column and read as null (unset).
  final StudioMedium? medium;

  /// The request or project this reference belongs to, if any.
  final int? workId;

  /// What this reference is filed under.
  final StudioReferenceCategory categoryType;

  /// Tag string when [categoryType] is `tag`, free text when it
  /// is `custom`, '' when it is `work`.
  final String categoryValue;

  /// User-assigned thumbnail image file name in the
  /// `studio_references/` folder (imported audio/video), or
  /// null: audio then shows the app icon and video a frame.
  final String? thumbnailPath;

  final DateTime createdAt;

  bool get isLocal => kind == StudioReferenceKind.file;

  /// Whether this reference is a file stored in the app (a
  /// manually added file, not a pointer at remote content): a
  /// `file` reference always is, and a `video` reference is one
  /// when its path is a file name rather than a URL — the same
  /// local/remote split the grid tile uses (see `_videoTile` in
  /// `references.dart`, which treats a non-openable path as a
  /// local video file). `url` and `link` references are never
  /// local files.
  bool get isManualFile {
    if (kind == StudioReferenceKind.file) return true;
    if (kind != StudioReferenceKind.video) return false;
    final Uri? uri = Uri.tryParse(path.trim());
    return uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'path': path,
    'note': note,
    'medium': medium?.name,
    'work_id': workId,
    'category_type': categoryType.name,
    'category_value': categoryValue,
    'thumbnail_path': thumbnailPath,
    'created_at': createdAt.toIso8601String(),
  };

  StudioReference copyWith({
    int? id,
    String? title,
    StudioReferenceKind? kind,
    String? path,
    String? note,
    StudioMedium? medium,
    int? workId,
    StudioReferenceCategory? categoryType,
    String? categoryValue,
    String? thumbnailPath,
    DateTime? createdAt,

    /// Clears [medium] (copyWith cannot set a nullable field to
    /// null on its own).
    bool clearMedium = false,
    bool clearThumbnail = false,
    bool clearWorkId = false,
  }) => StudioReference(
    id: id ?? this.id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    path: path ?? this.path,
    note: note ?? this.note,
    medium: clearMedium ? null : (medium ?? this.medium),
    workId: clearWorkId ? null : (workId ?? this.workId),
    categoryType: categoryType ?? this.categoryType,
    categoryValue: categoryValue ?? this.categoryValue,
    thumbnailPath: clearThumbnail
        ? null
        : (thumbnailPath ?? this.thumbnailPath),
    createdAt: createdAt ?? this.createdAt,
  );
}

/// Creator-mode ordering rule (Okami, 2026-12-05): manually added
/// files first, then newest first. The one shared ordering helper
/// for every reference list — `StudioRepository.allReferences`
/// applies it, so the References page, the reference picker, the
/// work-detail references grid, the attachment preview strips,
/// the note link picker and creator search all show local files
/// at the top without each sorting on its own.
///
/// Within each group (local files, then everything else) the
/// order is `createdAt` descending, `id` descending as the
/// tiebreak — the same newest-first order the lists had before,
/// only with the manual files pulled to the top.
int compareReferencesManualFirst(StudioReference a, StudioReference b) {
  final bool aManual = a.isManualFile;
  final bool bManual = b.isManualFile;
  if (aManual != bManual) return aManual ? -1 : 1;
  final int byDate = b.createdAt.compareTo(a.createdAt);
  if (byDate != 0) return byDate;
  return (b.id ?? 0).compareTo(a.id ?? 0);
}

/// §664 Refern-inspired smart folder: a saved search over
/// the reference library (query + category + medium + work).
/// Stored locally as JSON in SharedPreferences by the page;
/// normal folders stay the section-folders system.
class ReferenceSmartFolder {
  const ReferenceSmartFolder({
    required this.name,
    this.query = '',
    this.categoryValue,
    this.medium,
    this.workId,
  });

  factory ReferenceSmartFolder.fromJson(Map<String, dynamic> json) =>
      ReferenceSmartFolder(
        name: json['name']?.toString() ?? '',
        query: json['query']?.toString() ?? '',
        categoryValue: json['category_value']?.toString(),
        medium: StudioMedium.fromName(json['medium']?.toString()),
        workId: (json['work_id'] as num?)?.toInt(),
      );

  final String name;
  final String query;
  final String? categoryValue;
  final StudioMedium? medium;
  final int? workId;

  Map<String, dynamic> toJson() => {
    'name': name,
    'query': query,
    'category_value': categoryValue,
    'medium': medium?.name,
    'work_id': workId,
  };

  bool matches(StudioReference reference) {
    if (workId != null && reference.workId != workId) return false;
    if (categoryValue != null && reference.categoryValue != categoryValue) {
      return false;
    }
    if (!studioMediumMatches(medium, reference.medium)) return false;
    final String q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final String haystack = [
      reference.title,
      reference.note,
      reference.path,
      reference.categoryValue,
      reference.kind.label,
      reference.medium?.label ?? '',
    ].join(' ').toLowerCase();
    return q.split(RegExp(r'\s+')).every((word) => haystack.contains(word));
  }

  List<StudioReference> apply(List<StudioReference> references) =>
      references.where(matches).toList();
}

String encodeReferenceSmartFolders(List<ReferenceSmartFolder> folders) =>
    jsonEncode([for (final folder in folders) folder.toJson()]);

List<ReferenceSmartFolder> decodeReferenceSmartFolders(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [
      for (final Object? row in decoded)
        if (row is Map)
          ReferenceSmartFolder.fromJson(Map<String, dynamic>.from(row)),
    ].where((folder) => folder.name.trim().isNotEmpty).toList();
  } on Object {
    return const [];
  }
}
