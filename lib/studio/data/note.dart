/// One journal entry / note.
///
/// A note can be linked to a work item ([workId] — a request or a
/// project) or live unlinked in the journal. Stored locally in the
/// app's Drift database (`studio_notes_table`, raw SQL — no
/// generated table code; see StudioRepository).
class StudioNote {
  StudioNote({
    this.id,
    required this.title,
    this.body = '',
    this.workId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a note from a `studio_notes_table` row (`QueryRow.data`).
  factory StudioNote.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return StudioNote(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      body: row['body'] as String? ?? '',
      workId: row['work_id'] as int?,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioNote.fromJson(Map<String, dynamic> json) =>
      StudioNote.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String title;

  final String body;

  /// The request or project this note is about, if any.
  final int? workId;

  final DateTime createdAt;

  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'work_id': workId,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioNote copyWith({
    int? id,
    String? title,
    String? body,
    int? workId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => StudioNote(
    id: id ?? this.id,
    title: title ?? this.title,
    body: body ?? this.body,
    workId: workId ?? this.workId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
