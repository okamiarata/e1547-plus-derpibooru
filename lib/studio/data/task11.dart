import 'package:drift/drift.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/studio_task.dart';

/// Task 11 (Okami 2026-12-12): Tasks / Events + Reminds +
/// Notifications. Reuses [StudioTask] rows; this file adds the
/// notification centre log, the "Notify me" registry for
/// artists/feeds (tags stay in Subscriptions / FollowType.notify,
/// tasks/events carry their own `notify` flag), the Reminds
/// week ordering and .ics calendar import/export. Everything is
/// opt-in: nothing here notifies unless the user turned the
/// global switch on AND marked the item.

enum NotifyKind { task, event, tag, artist, feed, app, update }

enum NotificationStyle { small, large }

class NotificationLogEntry {
  const NotificationLogEntry({
    this.id,
    required this.kind,
    required this.title,
    this.body = '',
    this.imageUrl = '',
    this.read = false,
    required this.createdAt,
  });
  factory NotificationLogEntry.fromRow(Map<String, Object?> r) =>
      NotificationLogEntry(
        id: r['id'] as int?,
        kind: NotifyKind.values.asNameMap()[r['kind']] ?? NotifyKind.app,
        title: r['title'] as String? ?? '',
        body: r['body'] as String? ?? '',
        imageUrl: r['image_url'] as String? ?? '',
        read: (r['is_read'] as int? ?? 0) != 0,
        createdAt:
            DateTime.tryParse(r['created_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
  final int? id;
  final NotifyKind kind;
  final String title;
  final String body;
  final String imageUrl;
  final bool read;
  final DateTime createdAt;
}

class NotifySubscription {
  const NotifySubscription({
    this.id,
    required this.kind,
    required this.key,
    this.label = '',
    this.enabled = true,
  });
  factory NotifySubscription.fromRow(Map<String, Object?> r) =>
      NotifySubscription(
        id: r['id'] as int?,
        kind: NotifyKind.values.asNameMap()[r['kind']] ?? NotifyKind.artist,
        key: r['sub_key'] as String? ?? '',
        label: r['label'] as String? ?? '',
        enabled: (r['enabled'] as int? ?? 1) != 0,
      );
  final int? id;

  /// Only artist/feed live here; tag Notify-me is Subscriptions.
  final NotifyKind kind;
  final String key;
  final String label;
  final bool enabled;
  String get display => label.isNotEmpty ? label : key;
}

class NotificationCenterRepository {
  NotificationCenterRepository({required this.database});
  final GeneratedDatabase database;

  Future<int> log(NotificationLogEntry entry) async {
    await database.customStatement(
      'INSERT INTO notification_log_table '
      '(kind, title, body, image_url, is_read, created_at) '
      'VALUES (?, ?, ?, ?, 0, ?)',
      [
        entry.kind.name,
        entry.title,
        entry.body,
        entry.imageUrl,
        entry.createdAt.toIso8601String(),
      ],
    );
    final row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    StudioRepository.version.value++;
    return row.read<int>('id');
  }

  Future<List<NotificationLogEntry>> entries({int limit = 200}) async {
    final rows = await database
        .customSelect(
          'SELECT * FROM notification_log_table '
          'ORDER BY created_at DESC, id DESC LIMIT ?',
          variables: [Variable.withInt(limit)],
        )
        .get();
    return rows.map((r) => NotificationLogEntry.fromRow(r.data)).toList();
  }

  Future<int> unreadCount() async {
    final row = await database
        .customSelect(
          'SELECT COUNT(*) AS c FROM notification_log_table '
          'WHERE is_read = 0',
        )
        .getSingle();
    return row.read<int>('c');
  }

  Future<void> markRead(int id) async {
    await database.customStatement(
      'UPDATE notification_log_table SET is_read = 1 WHERE id = ?',
      [id],
    );
    StudioRepository.version.value++;
  }

  Future<void> markAllRead() async {
    await database.customStatement(
      'UPDATE notification_log_table SET is_read = 1',
    );
    StudioRepository.version.value++;
  }

  Future<void> clearLog() async {
    await database.customStatement('DELETE FROM notification_log_table');
    StudioRepository.version.value++;
  }

  Future<List<NotifySubscription>> subscriptions() async {
    final rows = await database
        .customSelect(
          'SELECT * FROM notify_subscriptions_table '
          'ORDER BY kind ASC, label ASC, sub_key ASC',
        )
        .get();
    return rows.map((r) => NotifySubscription.fromRow(r.data)).toList();
  }

  /// Adds or re-enables a Notify-me artist/feed. Tags are
  /// refused here on purpose: they live in Subscriptions only.
  Future<void> setSubscription(NotifySubscription sub) async {
    if (sub.kind != NotifyKind.artist && sub.kind != NotifyKind.feed) {
      throw ArgumentError(
        'Only artist/feed Notify-me lives here; tags use Subscriptions.',
      );
    }
    await database.customStatement(
      'INSERT INTO notify_subscriptions_table '
      '(kind, sub_key, label, enabled, created_at) VALUES (?, ?, ?, ?, ?) '
      'ON CONFLICT(kind, sub_key) DO UPDATE SET '
      'label = excluded.label, enabled = excluded.enabled',
      [
        sub.kind.name,
        sub.key.trim(),
        sub.label.trim(),
        sub.enabled ? 1 : 0,
        DateTime.now().toIso8601String(),
      ],
    );
    StudioRepository.version.value++;
  }

  Future<void> deleteSubscription(int id) async {
    await database.customStatement(
      'DELETE FROM notify_subscriptions_table WHERE id = ?',
      [id],
    );
    StudioRepository.version.value++;
  }

  Future<bool> isSubscribed(NotifyKind kind, String key) async {
    final rows = await database
        .customSelect(
          'SELECT enabled FROM notify_subscriptions_table '
          'WHERE kind = ? AND sub_key = ?',
          variables: [
            Variable.withString(kind.name),
            Variable.withString(key.trim()),
          ],
        )
        .get();
    return rows.isNotEmpty && (rows.single.data['enabled'] as int? ?? 0) != 0;
  }
}

/// Reminds: this week by closeness. Overdue (not done) first,
/// then everything whose reminder/due falls in the next 7 days,
/// nearest first. Done items never remind.
List<StudioTask> remindsThisWeek(List<StudioTask> tasks, {DateTime? now}) {
  final DateTime today = now ?? DateTime.now();
  final DateTime start = DateTime(today.year, today.month, today.day);
  final DateTime end = start.add(const Duration(days: 7));
  final List<StudioTask> due = tasks.where((t) {
    final DateTime? at = t.remindAt;
    return !t.done && at != null && at.isBefore(end);
  }).toList();
  due.sort((a, b) => a.remindAt!.compareTo(b.remindAt!));
  return due;
}

String remindBucket(StudioTask task, {DateTime? now}) {
  final DateTime today = now ?? DateTime.now();
  final DateTime start = DateTime(today.year, today.month, today.day);
  final DateTime at = task.remindAt ?? start;
  if (at.isBefore(start)) return 'Overdue';
  if (at.isBefore(start.add(const Duration(days: 1)))) return 'Today';
  if (at.isBefore(start.add(const Duration(days: 2)))) return 'Tomorrow';
  return 'This week';
}

/// Opt-in gate shared by every new notification (task 11).
bool shouldNotifyTask({
  required bool globalEnabled,
  required StudioTask task,
}) => globalEnabled && task.notify && !task.done && task.remindAt != null;

// ------------------------------------------------------------ .ics

String _icsEscape(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll(';', '\\;')
    .replaceAll(',', '\\,')
    .replaceAll('\n', '\\n');

String _icsUnescape(String s) => s
    .replaceAll('\\n', '\n')
    .replaceAll('\\,', ',')
    .replaceAll('\\;', ';')
    .replaceAll('\\\\', '\\');

String _icsDate(DateTime d) {
  final DateTime u = d.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${u.year}${two(u.month)}${two(u.day)}T'
      '${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
}

DateTime? _parseIcsDate(String value) {
  final String v = value.trim();
  final RegExpMatch? m = RegExp(
    r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$',
  ).firstMatch(v);
  if (m == null) return DateTime.tryParse(v);
  final bool utc = m.group(7) == 'Z';
  final List<int> p = [
    for (int i = 1; i <= 6; i++) int.tryParse(m.group(i) ?? '') ?? 0,
  ];
  return utc
      ? DateTime.utc(p[0], p[1], p[2], p[3], p[4], p[5]).toLocal()
      : DateTime(p[0], p[1], p[2], p[3], p[4], p[5]);
}

/// Exports tasks/events with a date as a calendar file.
/// Events become VEVENT; to-dos become VTODO with DUE.
String exportIcs(List<StudioTask> tasks) {
  final StringBuffer out = StringBuffer()
    ..writeln('BEGIN:VCALENDAR')
    ..writeln('VERSION:2.0')
    ..writeln('PRODID:-//FluffyHoof//Tasks Events//EN');
  for (final StudioTask t in tasks) {
    final DateTime? at = t.dueDate ?? t.reminderAt;
    if (at == null) continue;
    final String uid = t.externalUid.isNotEmpty
        ? t.externalUid
        : 'fluffyhoof-task-${t.id ?? t.title.hashCode}@local';
    if (t.isEvent) {
      out
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:$uid')
        ..writeln('DTSTAMP:${_icsDate(DateTime.now())}')
        ..writeln('DTSTART:${_icsDate(at)}')
        ..writeln('SUMMARY:${_icsEscape(t.title)}');
      if (t.notes.isNotEmpty) {
        out.writeln('DESCRIPTION:${_icsEscape(t.notes)}');
      }
      if (t.location.isNotEmpty) {
        out.writeln('LOCATION:${_icsEscape(t.location)}');
      }
      out.writeln('END:VEVENT');
    } else {
      out
        ..writeln('BEGIN:VTODO')
        ..writeln('UID:$uid')
        ..writeln('DTSTAMP:${_icsDate(DateTime.now())}')
        ..writeln('DUE:${_icsDate(at)}')
        ..writeln('SUMMARY:${_icsEscape(t.title)}');
      if (t.notes.isNotEmpty) {
        out.writeln('DESCRIPTION:${_icsEscape(t.notes)}');
      }
      out
        ..writeln('STATUS:${t.done ? 'COMPLETED' : 'NEEDS-ACTION'}')
        ..writeln('END:VTODO');
    }
  }
  out.writeln('END:VCALENDAR');
  return out.toString();
}

/// Parses VEVENT/VTODO blocks. Recurrence (RRULE) is NOT
/// expanded: only the first occurrence imports (honest limit,
/// surfaced in the UI copy).
List<StudioTask> parseIcs(String text) {
  // Unfold continuation lines (leading space/tab).
  final List<String> lines = [];
  for (final String raw in text.split(RegExp(r'\r\n|\n|\r'))) {
    if ((raw.startsWith(' ') || raw.startsWith('\t')) && lines.isNotEmpty) {
      lines[lines.length - 1] += raw.substring(1);
    } else {
      lines.add(raw);
    }
  }
  final List<StudioTask> out = [];
  Map<String, String>? current;
  String? component;
  for (final String line in lines) {
    final int colon = line.indexOf(':');
    if (colon < 0) continue;
    final String name = line.substring(0, colon).split(';').first.toUpperCase();
    final String value = line.substring(colon + 1);
    if (name == 'BEGIN' && (value == 'VEVENT' || value == 'VTODO')) {
      component = value;
      current = {};
    } else if (name == 'END' && current != null && value == component) {
      final Map<String, String> f = current;
      final String title = _icsUnescape(f['SUMMARY'] ?? '').trim();
      final DateTime? start = _parseIcsDate(f['DTSTART'] ?? f['DUE'] ?? '');
      if (title.isNotEmpty && start != null) {
        out.add(
          StudioTask(
            title: title,
            notes: _icsUnescape(f['DESCRIPTION'] ?? ''),
            dueDate: start,
            reminderAt: component == 'VEVENT' ? start : null,
            done: (f['STATUS'] ?? '') == 'COMPLETED',
            kind: component == 'VEVENT'
                ? StudioTaskKind.event
                : StudioTaskKind.task,
            location: _icsUnescape(f['LOCATION'] ?? ''),
            externalUid: (f['UID'] ?? '').trim(),
          ),
        );
      }
      current = null;
      component = null;
    } else if (current != null) {
      current[name] = value;
    }
  }
  return out;
}
