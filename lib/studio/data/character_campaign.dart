/// A roleplay campaign of the characters-mode Tasks page: a
/// named campaign (with the system it is played in, when any)
/// that holds its own pending-mission list ("bitácora").
///
/// Stored locally in the app's Drift database
/// (`character_campaigns_table`, raw SQL — no generated table
/// code; see CharacterRepository). Missions live in
/// `character_missions_table` ([CharacterMission]).
class CharacterCampaign {
  CharacterCampaign({
    this.id,
    required this.name,
    this.system = '',
    this.notes = '',
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a campaign from a `character_campaigns_table` row
  /// (`QueryRow.data`).
  factory CharacterCampaign.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return CharacterCampaign(
      id: row['id'] as int?,
      name: row['name'] as String? ?? '',
      system: row['system'] as String? ?? '',
      notes: row['notes'] as String? ?? '',
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory CharacterCampaign.fromJson(Map<String, dynamic> json) =>
      CharacterCampaign.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String name;

  /// The roleplay system the campaign is played in (e.g. `'D&D
  /// 5e'` — see `kRoleplaySystems`), or empty when none is used.
  final String system;

  final String notes;

  final DateTime createdAt;

  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'system': system,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  CharacterCampaign copyWith({
    int? id,
    String? name,
    String? system,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => CharacterCampaign(
    id: id ?? this.id,
    name: name ?? this.name,
    system: system ?? this.system,
    notes: notes ?? this.notes,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// One pending mission of a campaign's bitácora: a checkable
/// to-do that belongs to exactly one [CharacterCampaign].
///
/// Stored locally in the app's Drift database
/// (`character_missions_table`, raw SQL — no generated table
/// code; see CharacterRepository). [position] orders the
/// missions inside their campaign (0 = first); checking a
/// mission off only flips [done], like `StudioTask`'s
/// `setTaskDone` — it writes no history entry.
class CharacterMission {
  CharacterMission({
    this.id,
    required this.campaignId,
    required this.title,
    this.notes = '',
    this.done = false,
    this.position = 0,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a mission from a `character_missions_table` row
  /// (`QueryRow.data`).
  factory CharacterMission.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return CharacterMission(
      id: row['id'] as int?,
      campaignId: row['campaign_id'] as int? ?? 0,
      title: row['title'] as String? ?? '',
      notes: row['notes'] as String? ?? '',
      done: (row['done'] as int? ?? 0) != 0,
      position: row['position'] as int? ?? 0,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory CharacterMission.fromJson(Map<String, dynamic> json) =>
      CharacterMission.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final int campaignId;

  final String title;

  final String notes;

  final bool done;

  final int position;

  final DateTime createdAt;

  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'campaign_id': campaignId,
    'title': title,
    'notes': notes,
    'done': done ? 1 : 0,
    'position': position,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  CharacterMission copyWith({
    int? id,
    int? campaignId,
    String? title,
    String? notes,
    bool? done,
    int? position,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => CharacterMission(
    id: id ?? this.id,
    campaignId: campaignId ?? this.campaignId,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    done: done ?? this.done,
    position: position ?? this.position,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// One task about character creation, of the characters-mode
/// Tasks page's Creation tab: something to do while making a
/// character (a reference sheet, a backstory, a design decision).
///
/// Stored locally in the app's Drift database
/// (`character_creation_tasks_table`, raw SQL — no generated
/// table code; see CharacterRepository). This is a separate
/// table from `studio_tasks_table` on purpose: the creator
/// Tasks page lists every studio task, so character tasks kept
/// there would leak into creator mode — and its editor lives in
/// `tasks.dart`, owned by another agent. [characterId] is
/// nullable: a task can be about one character, or general
/// character-creation work with no character attached.
class CharacterCreationTask {
  CharacterCreationTask({
    this.id,
    this.characterId,
    required this.title,
    this.notes = '',
    this.dueDate,
    this.done = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a task from a `character_creation_tasks_table` row
  /// (`QueryRow.data`).
  factory CharacterCreationTask.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    return CharacterCreationTask(
      id: row['id'] as int?,
      characterId: row['character_id'] as int?,
      title: row['title'] as String? ?? '',
      notes: row['notes'] as String? ?? '',
      dueDate: _parseDateOrNull(row['due_date']),
      done: (row['done'] as int? ?? 0) != 0,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory CharacterCreationTask.fromJson(Map<String, dynamic> json) =>
      CharacterCreationTask.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  static DateTime? _parseDateOrNull(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  final int? id;

  /// The character this task is about, if any (a
  /// `characters_table` id); null is general creation work.
  final int? characterId;

  final String title;

  final String notes;

  /// Calendar day this task is due, if any.
  final DateTime? dueDate;

  final bool done;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// True when [day] is this task's due date (calendar-day
  /// comparison, time of day ignored).
  bool dueOn(DateTime day) {
    final DateTime? due = dueDate;
    if (due == null) return false;
    return due.year == day.year && due.month == day.month && due.day == day.day;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'character_id': characterId,
    'title': title,
    'notes': notes,
    'due_date': dueDate?.toIso8601String(),
    'done': done ? 1 : 0,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  CharacterCreationTask copyWith({
    int? id,
    int? characterId,
    String? title,
    String? notes,
    DateTime? dueDate,
    bool? done,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => CharacterCreationTask(
    id: id ?? this.id,
    characterId: characterId ?? this.characterId,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    dueDate: dueDate ?? this.dueDate,
    done: done ?? this.done,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
