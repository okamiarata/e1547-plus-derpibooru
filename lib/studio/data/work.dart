import 'dart:convert';

/// What kind of studio work this is.
///
/// Requests, trades and personal works are tracked on the Requests
/// page; projects on the Projects page. They share one table (and
/// one model) because they share every field — the design only
/// splits them into two sections.
enum StudioWorkKind {
  request('Commission request'),
  trade('Art trade'),
  personal('Personal work'),
  project('Project');

  const StudioWorkKind(this.label);

  final String label;

  static StudioWorkKind fromName(String? name) =>
      StudioWorkKind.values.firstWhere(
        (kind) => kind.name == name,
        orElse: () => StudioWorkKind.request,
      );
}

/// Where a work item is in its life.
///
/// `done` means finished but not yet delivered or published — that
/// is what the Finished page lists. `delivered` / `published`
/// leave the Finished page.
enum StudioWorkStatus {
  pending('Pending'),
  inProgress('In progress'),
  done('Done'),
  delivered('Delivered'),
  published('Published');

  const StudioWorkStatus(this.label);

  final String label;

  static StudioWorkStatus fromName(String? name) =>
      StudioWorkStatus.values.firstWhere(
        (status) => status.name == name,
        orElse: () => StudioWorkStatus.pending,
      );
}

enum StudioWorkUrgency {
  low('Low'),
  medium('Medium'),
  high('High');

  const StudioWorkUrgency(this.label);

  final String label;

  static StudioWorkUrgency fromName(String? name) =>
      StudioWorkUrgency.values.firstWhere(
        (urgency) => urgency.name == name,
        orElse: () => StudioWorkUrgency.medium,
      );
}

/// One commission request, art trade, personal work or project.
///
/// Stored locally in the app's Drift database
/// (`studio_works_table`, raw SQL — no generated table code; see
/// StudioRepository). Requests carry a [requester]; projects
/// usually don't. [dueDate] is a calendar day (midnight) when the
/// work is due — the Tasks page shows works on their due dates.
class StudioWork {
  StudioWork({
    this.id,
    required this.title,
    this.kind = StudioWorkKind.request,
    this.requester = '',
    this.description = '',
    this.tags = const [],
    this.urgency = StudioWorkUrgency.medium,
    this.technique = '',
    this.dueDate,
    this.status = StudioWorkStatus.pending,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a work item from a `studio_works_table` row
  /// (`QueryRow.data`).
  factory StudioWork.fromRow(Map<String, Object?> row) {
    List<String> tags = [];
    final Object? rawTags = row['tags'];
    if (rawTags is String && rawTags.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawTags);
        if (decoded is List) {
          tags = decoded.map((tag) => tag.toString()).toList();
        }
      } on FormatException {
        tags = [];
      }
    }
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return StudioWork(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      kind: StudioWorkKind.fromName(row['kind'] as String?),
      requester: row['requester'] as String? ?? '',
      description: row['description'] as String? ?? '',
      tags: tags,
      urgency: StudioWorkUrgency.fromName(row['urgency'] as String?),
      technique: row['technique'] as String? ?? '',
      dueDate: _parseDateOrNull(row['due_date']),
      status: StudioWorkStatus.fromName(row['status'] as String?),
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioWork.fromJson(Map<String, dynamic> json) =>
      StudioWork.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  static DateTime? _parseDateOrNull(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  final int? id;

  final String title;

  final StudioWorkKind kind;

  /// Who asked for this work (requests and trades); empty for
  /// personal works and projects.
  final String requester;

  final String description;

  final List<String> tags;

  final StudioWorkUrgency urgency;

  /// e.g. digital illustration, watercolor, 3D, pixel art…
  final String technique;

  /// Calendar day this work is due, if any.
  final DateTime? dueDate;

  final StudioWorkStatus status;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// Finished but not yet delivered or published: listed on the
  /// Finished page.
  bool get isFinished => status == StudioWorkStatus.done;

  /// Still being worked on (or waiting to start).
  bool get isOpen =>
      status == StudioWorkStatus.pending ||
      status == StudioWorkStatus.inProgress;

  /// True when [day] is this work's due date (calendar-day
  /// comparison, time of day ignored).
  bool dueOn(DateTime day) {
    final DateTime? due = dueDate;
    if (due == null) return false;
    return due.year == day.year && due.month == day.month && due.day == day.day;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'requester': requester,
    'description': description,
    'tags': jsonEncode(tags),
    'urgency': urgency.name,
    'technique': technique,
    'due_date': dueDate?.toIso8601String(),
    'status': status.name,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioWork copyWith({
    int? id,
    String? title,
    StudioWorkKind? kind,
    String? requester,
    String? description,
    List<String>? tags,
    StudioWorkUrgency? urgency,
    String? technique,
    DateTime? dueDate,
    StudioWorkStatus? status,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => StudioWork(
    id: id ?? this.id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    requester: requester ?? this.requester,
    description: description ?? this.description,
    tags: tags ?? this.tags,
    urgency: urgency ?? this.urgency,
    technique: technique ?? this.technique,
    dueDate: dueDate ?? this.dueDate,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
