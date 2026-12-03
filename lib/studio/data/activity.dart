/// One entry of the creator's History: a recent change in any
/// studio section.
///
/// Append-only: the repository logs an entry on every studio write
/// (create / update / delete / status change / mark). The
/// browsing-history page (`HistoriesPage`) is a different thing —
/// this log is about what the user changed in the creator
/// sections, not what they viewed.
///
/// Stored locally in the app's Drift database
/// (`studio_history_table`, raw SQL — no generated table code; see
/// StudioRepository).
class StudioActivity {
  StudioActivity({
    this.id,
    required this.action,
    required this.section,
    required this.target,
    this.detail,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  /// Builds an entry from a `studio_history_table` row
  /// (`QueryRow.data`).
  factory StudioActivity.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return StudioActivity(
      id: row['id'] as int?,
      action: row['action'] as String? ?? '',
      section: row['section'] as String? ?? '',
      target: row['target'] as String? ?? '',
      detail: row['detail'] as String?,
      createdAt: parseDate(row['created_at']),
    );
  }

  factory StudioActivity.fromJson(Map<String, dynamic> json) =>
      StudioActivity.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  /// What happened: `created`, `updated`, `deleted`, `status`,
  /// `marked`, `unmarked`, `synced`…
  final String action;

  /// Which section it happened in: `request`, `project`,
  /// `reference`, `note`, `task`, `published`, `character`.
  final String section;

  /// The thing it happened to (work title, reference title, …).
  final String target;

  /// Extra detail (e.g. the new status, or the old → new mark).
  final String? detail;

  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'action': action,
    'section': section,
    'target': target,
    'detail': detail,
    'created_at': createdAt.toIso8601String(),
  };
}
