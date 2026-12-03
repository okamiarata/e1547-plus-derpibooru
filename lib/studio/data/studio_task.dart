/// One extra to-do task of the creator's Tasks page.
///
/// Besides these manual tasks, the Tasks page also shows the
/// studio works (requests and projects) on their due dates — those
/// are not rows here, they are read from `studio_works_table`.
///
/// [reminderAt] is an in-app reminder: the Tasks page surfaces
/// tasks whose reminder time has come (a "Reminders due" section)
/// — no OS notification is scheduled for them (the app has no
/// timezone setup for scheduled notifications; see PHILOMENA.md
/// round 18).
///
/// Stored locally in the app's Drift database
/// (`studio_tasks_table`, raw SQL — no generated table code; see
/// StudioRepository).
class StudioTask {
  StudioTask({
    this.id,
    required this.title,
    this.notes = '',
    this.dueDate,
    this.reminderAt,
    this.done = false,
    this.workId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a task from a `studio_tasks_table` row (`QueryRow.data`).
  factory StudioTask.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return StudioTask(
      id: row['id'] as int?,
      title: row['title'] as String? ?? '',
      notes: row['notes'] as String? ?? '',
      dueDate: _parseDateOrNull(row['due_date']),
      reminderAt: _parseDateOrNull(row['reminder_at']),
      done: (row['done'] as int? ?? 0) != 0,
      workId: row['work_id'] as int?,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioTask.fromJson(Map<String, dynamic> json) =>
      StudioTask.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  static DateTime? _parseDateOrNull(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  final int? id;

  final String title;

  final String notes;

  /// Calendar day this task is due, if any.
  final DateTime? dueDate;

  /// When to remind about this task, if any.
  final DateTime? reminderAt;

  final bool done;

  /// The request or project this task belongs to, if any.
  final int? workId;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// True when the reminder time has come and the task is not done.
  bool get isReminderDue {
    final DateTime? reminder = reminderAt;
    return reminder != null && !done && !reminder.isAfter(DateTime.now());
  }

  /// True when [day] is this task's due date (calendar-day
  /// comparison, time of day ignored).
  bool dueOn(DateTime day) {
    final DateTime? due = dueDate;
    if (due == null) return false;
    return due.year == day.year && due.month == day.month && due.day == day.day;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'notes': notes,
    'due_date': dueDate?.toIso8601String(),
    'reminder_at': reminderAt?.toIso8601String(),
    'done': done ? 1 : 0,
    'work_id': workId,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioTask copyWith({
    int? id,
    String? title,
    String? notes,
    DateTime? dueDate,
    DateTime? reminderAt,
    bool? done,
    int? workId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => StudioTask(
    id: id ?? this.id,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    dueDate: dueDate ?? this.dueDate,
    reminderAt: reminderAt ?? this.reminderAt,
    done: done ?? this.done,
    workId: workId ?? this.workId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
