import 'dart:convert';

import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/work.dart';
import 'package:flutter/foundation.dart';

/// One to-do task or calendar event of Tasks / Events (task 11).
///
/// Besides these manual tasks, the Tasks page also shows the
/// studio works (requests and projects) on their due dates — those
/// are not rows here, they are read from `studio_works_table`.
///
/// The reminder is an in-app reminder: the Tasks page surfaces
/// tasks whose reminder time has come (a "Reminders due" section)
/// — no OS notification is scheduled for them (the app has no
/// timezone setup for scheduled notifications; see PHILOMENA.md
/// round 18).
///
/// Stored locally in the app's Drift database
/// (`studio_tasks_table`, raw SQL — no generated table code; see
/// StudioRepository).
/// Task 11: a row is either a to-do task or a calendar event;
/// both live in the same table/page (Tasks / Events).
enum StudioTaskKind { task, event }

/// §218 (Okami 2026-12-13): which section a row belongs to.
/// [tasks] is the global Tasks / Events; [missions] is the
/// Fiction Missions / Quests (roleplay mission tasks, quests
/// as the adventures instead of events). Same table, same
/// editor/page logic, separate lists.
enum StudioTaskScope { tasks, missions }

/// What kind of event it is (§185, Okami 2026-12-12: meet,
/// expo, convention, bazaar, appointment + proposed types).
/// Only meaningful when [StudioTask.kind] is event; stored by
/// name in `event_type`, empty for tasks/legacy rows. [other]
/// keeps the free text in [StudioTask.eventTypeCustom].
enum StudioEventType {
  meet('Meet'),
  expo('Expo'),
  convention('Convention'),
  bazaar('Bazaar'),
  appointment('Appointment'),
  workshop('Workshop'),
  classCourse('Class / course'),
  stream('Stream / live'),
  concert('Concert'),
  photoshoot('Photoshoot'),
  travel('Travel'),
  other('Other');

  const StudioEventType(this.label);
  final String label;

  static StudioEventType? fromName(String? name) {
    for (final StudioEventType type in values) {
      if (type.name == name) return type;
    }
    return null;
  }
}

/// What kind of quest it is (§218, proposed types). Only
/// meaningful for a quest (kind event in missions scope);
/// stored by name in `event_type`, which the scope
/// disambiguates from [StudioEventType]. [other] keeps the
/// free text in [StudioTask.eventTypeCustom].
enum StudioQuestType {
  adventure('Adventure'),
  exploration('Exploration'),
  rescue('Rescue'),
  escort('Escort'),
  delivery('Delivery'),
  investigation('Investigation'),
  battle('Battle'),
  social('Social'),
  other('Other');

  const StudioQuestType(this.label);
  final String label;

  static StudioQuestType? fromName(String? name) {
    for (final StudioQuestType type in values) {
      if (type.name == name) return type;
    }
    return null;
  }
}

/// One app element linked to a task/event (§187): a work,
/// character, note/journal, material, reference, story,
/// wiki/lore entry, contact or pasted link. [kind] names the
/// element type, [ref] its row id (as text) or URL, [title]
/// its display name at link time.
@immutable
class StudioTaskLink {
  const StudioTaskLink({
    required this.kind,
    required this.ref,
    this.title = '',
  });

  factory StudioTaskLink.fromJson(Map<String, dynamic> json) => StudioTaskLink(
    kind: json['kind'] as String? ?? '',
    ref: json['ref'] as String? ?? '',
    title: json['title'] as String? ?? '',
  );

  final String kind;
  final String ref;
  final String title;

  String get label => switch (kind) {
    'work' => 'Work',
    'character' => 'Character',
    'note' => 'Note / Journal',
    'material' => 'Material',
    'reference' => 'Reference',
    'story' => 'Story / Fanfic',
    'lore' => 'Wiki / Lore',
    'contact' => 'Contact',
    'comic' => 'Comic',
    'folder' => 'Folder',
    'template' => 'Custom Template',
    'manual' => 'Published work',
    'post' => 'Post',
    'image' => 'Image',
    'video' => 'Video',
    'music' => 'Music',
    'wiki' => 'Wiki',
    'file' => 'File',
    'service' => 'Service / Subscription',
    'wishlist' => 'Wishlist',
    'shopList' => 'Shop List',
    'playlist' => 'Playlist',
    'resource' => 'Resource',
    'useful' => 'Useful Site',
    'download' => 'Download',
    'task' => 'Task / Event',
    'mission' => 'Mission / Quest',
    'link' => 'Link',
    _ => kind,
  };

  Map<String, dynamic> toJson() => {'kind': kind, 'ref': ref, 'title': title};

  @override
  bool operator ==(Object other) =>
      other is StudioTaskLink && other.kind == kind && other.ref == ref;

  @override
  int get hashCode => Object.hash(kind, ref);
}

/// One event attendee (§188): a saved contact (existing or
/// created from the editor). [contactId] links the contact;
/// [name] is the snapshot shown even if it is later deleted.
@immutable
class StudioTaskAttendee {
  const StudioTaskAttendee({required this.contactId, required this.name});

  factory StudioTaskAttendee.fromJson(Map<String, dynamic> json) =>
      StudioTaskAttendee(
        contactId: (json['contact_id'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? '',
      );

  final int contactId;
  final String name;

  Map<String, dynamic> toJson() => {'contact_id': contactId, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is StudioTaskAttendee && other.contactId == contactId;

  @override
  int get hashCode => contactId.hashCode;
}

/// One checkable activity of a task (§203, Okami
/// 2026-12-12): a checklist entry with a check-in box. A
/// task cannot be marked finished until every activity is
/// checked.
@immutable
class StudioTaskActivity {
  const StudioTaskActivity({
    required this.title,
    this.done = false,
    this.phase = '',
  });

  factory StudioTaskActivity.fromJson(Map<String, dynamic> json) =>
      StudioTaskActivity(
        title: json['title'] as String? ?? '',
        done: json['done'] == true || json['done'] == 1,
        phase: json['phase'] as String? ?? '',
      );

  final String title;
  final bool done;

  /// §217: [StudioWorkStatus] name when this activity was
  /// auto-created from a linked request/project's phases;
  /// empty for a manual activity. Phase activities are
  /// locked: their check-in only changes with the work's
  /// status, never by hand in the task.
  final String phase;

  bool get isPhase => phase.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'title': title,
    'done': done,
    if (phase.isNotEmpty) 'phase': phase,
  };

  StudioTaskActivity copyWith({String? title, bool? done, String? phase}) =>
      StudioTaskActivity(
        title: title ?? this.title,
        done: done ?? this.done,
        phase: phase ?? this.phase,
      );

  @override
  bool operator ==(Object other) =>
      other is StudioTaskActivity &&
      other.title == title &&
      other.done == done &&
      other.phase == phase;

  @override
  int get hashCode => Object.hash(title, done, phase);
}

/// §217 (Okami 2026-12-13): the activities a task linked to a
/// request/project gets automatically — one per phase of the
/// work. Phases before the current one are checked in; the
/// current phase is checked only once the work is Published
/// (then every activity is checked and the task may finish).
List<StudioTaskActivity> phaseActivitiesFor(StudioWorkStatus status) => [
  for (final StudioWorkStatus phase in StudioWorkStatus.values)
    StudioTaskActivity(
      title: phase.label,
      phase: phase.name,
      done: phase.index < status.index || status == StudioWorkStatus.published,
    ),
];

List<StudioTaskActivity> _activitiesFromRow(Object? raw) {
  if (raw is! String || raw.isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is List) {
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(StudioTaskActivity.fromJson)
          .where((a) => a.title.trim().isNotEmpty)
          .toList();
    }
  } on FormatException {
    return const [];
  }
  return const [];
}

List<StudioTaskAttendee> _attendeesFromRow(Object? raw) {
  if (raw is! String || raw.isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is List) {
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(StudioTaskAttendee.fromJson)
          .where((a) => a.contactId != 0 && a.name.isNotEmpty)
          .toList();
    }
  } on FormatException {
    return const [];
  }
  return const [];
}

List<StudioTaskLink> _taskLinksFromRow(Object? raw) {
  if (raw is! String || raw.isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is List) {
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(StudioTaskLink.fromJson)
          .where((link) => link.kind.isNotEmpty && link.ref.isNotEmpty)
          .toList();
    }
  } on FormatException {
    return const [];
  }
  return const [];
}

NoteImage? _coverFromRow(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      final NoteImage image = NoteImage.fromJson(decoded);
      return image.value.isEmpty ? null : image;
    }
  } on FormatException {
    return null;
  }
  return null;
}

class StudioTask {
  StudioTask({
    this.id,
    required this.title,
    this.notes = '',
    this.dueDate,
    this.reminderAt,
    this.done = false,
    this.workId,
    this.kind = StudioTaskKind.task,
    this.scope = StudioTaskScope.tasks,
    this.notify = false,
    this.location = '',
    this.eventType,
    this.eventTypeCustom = '',
    this.rawTypeName = '',
    this.notificationSoundPath = '',
    this.cover,
    this.linkedItems = const [],
    this.attendees = const [],
    this.activities = const [],
    this.externalUid = '',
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
      kind: row['kind'] == 'event' ? StudioTaskKind.event : StudioTaskKind.task,
      scope: row['scope'] == 'missions'
          ? StudioTaskScope.missions
          : StudioTaskScope.tasks,
      notify: (row['notify'] as int? ?? 0) != 0,
      location: row['location'] as String? ?? '',
      eventType: StudioEventType.fromName(row['event_type'] as String?),
      eventTypeCustom: row['event_type_custom'] as String? ?? '',
      rawTypeName: row['event_type'] as String? ?? '',
      notificationSoundPath: row['notification_sound_path'] as String? ?? '',
      cover: _coverFromRow(row['cover']),
      linkedItems: _taskLinksFromRow(row['linked_items']),
      attendees: _attendeesFromRow(row['attendees']),
      activities: _activitiesFromRow(row['activities']),
      externalUid: row['external_uid'] as String? ?? '',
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

  final StudioTaskKind kind;

  /// §218: Tasks / Events or Fiction Missions / Quests.
  final StudioTaskScope scope;

  bool get isMissionScope => scope == StudioTaskScope.missions;

  /// A quest is an event-kind row in missions scope.
  bool get isQuest => isMissionScope && isEvent;

  /// Opt-in "Notify me" for this task/event (task 11). Only
  /// fires when the global notifications switch is also on.
  final bool notify;

  final String location;

  /// Event type (§185); null for tasks and legacy events.
  final StudioEventType? eventType;

  /// Free-text type when [eventType] is [StudioEventType.other].
  final String eventTypeCustom;

  /// §218: stored `event_type` name verbatim (quest types
  /// are not [StudioEventType] values).
  final String rawTypeName;

  /// Display label: custom text for Other, else the type label.
  /// Per-item custom notification audio (§186); empty uses
  /// the global notification sound from Settings.
  final String notificationSoundPath;

  /// Hover/cover image (§187): file, image URL or post link,
  /// same [NoteImage] sources as journal covers.
  final NoteImage? cover;

  /// App elements linked to this task/event (§187).
  final List<StudioTaskLink> linkedItems;

  /// Event attendees (§188), from the Contact List.
  final List<StudioTaskAttendee> attendees;

  /// Checkable activities (§203); tasks only, events keep
  /// none. The task cannot be finished while any activity
  /// is unchecked.
  final List<StudioTaskActivity> activities;

  int get activitiesDone => activities.where((a) => a.done).length;

  /// §217: the linked request/project, whether linked through
  /// the Linked work dropdown ([workId]) or as a linked
  /// element (§187). Its phases drive the activities.
  int? get linkedWorkId {
    if (workId != null) return workId;
    for (final StudioTaskLink link in linkedItems) {
      if (link.kind == 'work') return int.tryParse(link.ref);
    }
    return null;
  }

  bool get hasPhaseActivities => activities.any((a) => a.isPhase);

  /// §203: finished is only allowed once every activity
  /// is checked (no activities = always allowed).
  bool get canFinish => activities.every((a) => a.done);

  /// Done as it may be shown/stored: never finished with
  /// unchecked activities.
  bool get effectiveDone => done && canFinish;

  /// Quest type (§218), read from the same stored name.
  StudioQuestType? get questType =>
      isMissionScope ? StudioQuestType.fromName(_storedTypeName) : null;

  String get _storedTypeName =>
      rawTypeName.isNotEmpty ? rawTypeName : eventType?.name ?? '';

  String get eventTypeLabel {
    if (isMissionScope) {
      final StudioQuestType? type = questType;
      return type == StudioQuestType.other && eventTypeCustom.trim().isNotEmpty
          ? eventTypeCustom.trim()
          : type?.label ?? '';
    }
    return eventType == StudioEventType.other &&
            eventTypeCustom.trim().isNotEmpty
        ? eventTypeCustom.trim()
        : eventType?.label ?? '';
  }

  /// UID from an imported .ics file, for dedupe on re-import.
  final String externalUid;

  bool get isEvent => kind == StudioTaskKind.event;

  /// When this item wants attention: reminder first, else due.
  DateTime? get remindAt => reminderAt ?? dueDate;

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
    'kind': kind.name,
    'scope': scope.name,
    'notify': notify ? 1 : 0,
    'location': location,
    'event_type': _storedTypeName,
    'event_type_custom': eventTypeCustom,
    'notification_sound_path': notificationSoundPath,
    'cover': cover == null ? '' : jsonEncode(cover!.toJson()),
    'linked_items': jsonEncode(linkedItems.map((l) => l.toJson()).toList()),
    'attendees': jsonEncode(attendees.map((a) => a.toJson()).toList()),
    'activities': jsonEncode(activities.map((a) => a.toJson()).toList()),
    'external_uid': externalUid,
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
    StudioTaskKind? kind,
    StudioTaskScope? scope,
    bool? notify,
    String? location,
    StudioEventType? eventType,
    String? eventTypeCustom,
    String? rawTypeName,
    String? notificationSoundPath,
    NoteImage? cover,
    List<StudioTaskLink>? linkedItems,
    List<StudioTaskAttendee>? attendees,
    List<StudioTaskActivity>? activities,
    String? externalUid,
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
    kind: kind ?? this.kind,
    scope: scope ?? this.scope,
    notify: notify ?? this.notify,
    location: location ?? this.location,
    eventType: eventType ?? this.eventType,
    eventTypeCustom: eventTypeCustom ?? this.eventTypeCustom,
    rawTypeName: rawTypeName ?? this.rawTypeName,
    notificationSoundPath: notificationSoundPath ?? this.notificationSoundPath,
    cover: cover ?? this.cover,
    linkedItems: linkedItems ?? this.linkedItems,
    attendees: attendees ?? this.attendees,
    activities: activities ?? this.activities,
    externalUid: externalUid ?? this.externalUid,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
