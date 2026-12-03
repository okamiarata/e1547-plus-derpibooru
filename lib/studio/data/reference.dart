/// What a reference is: a file copied into the app, an image URL,
/// or any other link (a post, a board, a document…).
enum StudioReferenceKind {
  file('File'),
  url('Image URL'),
  link('Link');

  const StudioReferenceKind(this.label);

  final String label;

  static StudioReferenceKind fromName(String? name) =>
      StudioReferenceKind.values.firstWhere(
        (kind) => kind.name == name,
        orElse: () => StudioReferenceKind.link,
      );
}

/// One entry of the reference library.
///
/// A reference can be linked to a work item ([workId] — a request
/// or a project) or live unlinked in the library. `file`
/// references are files copied into the app support directory's
/// `studio_references/` folder — [path] is the file name there.
/// `url` and `link` references store the full URL in [path].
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
    this.workId,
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

    return StudioReference(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      kind: StudioReferenceKind.fromName(row['kind'] as String?),
      path: row['path'] as String? ?? '',
      note: row['note'] as String? ?? '',
      workId: row['work_id'] as int?,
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

  /// The request or project this reference belongs to, if any.
  final int? workId;

  final DateTime createdAt;

  bool get isLocal => kind == StudioReferenceKind.file;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'path': path,
    'note': note,
    'work_id': workId,
    'created_at': createdAt.toIso8601String(),
  };

  StudioReference copyWith({
    int? id,
    String? title,
    StudioReferenceKind? kind,
    String? path,
    String? note,
    int? workId,
    DateTime? createdAt,
  }) => StudioReference(
    id: id ?? this.id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    path: path ?? this.path,
    note: note ?? this.note,
    workId: workId ?? this.workId,
    createdAt: createdAt ?? this.createdAt,
  );
}
