/// §310 — Google Calendar + Google Tasks sync (no Workspace).
///
/// Okami asked (2026-12-13) whether Tasks/Events can also go to
/// Google now that Google sign-in exists for Drive (§292), and
/// whether tasks can go to Google Keep. Keep's official API is
/// Workspace-only (domain-wide delegation by an admin), so a
/// personal Gmail account cannot authorize it; Calendar and Tasks
/// work free with a personal account and reuse the same Google
/// Cloud project and OAuth client IDs as Drive.
///
/// Scopes are requested per feature, only when its switch is on:
/// - Calendar: `calendar.app.created` — the narrowest write scope:
///   FluffyHoofs makes one secondary calendar («FluffyHoofs») and can
///   only see/change events on calendars it created, never the
///   user's other calendars. (Broader `calendar.events` is not
///   needed and not requested.)
/// - Tasks: `auth/tasks` — Google offers no narrower write scope;
///   the sync only touches the «FluffyHoofs» list it creates/finds.
///
/// Sync is manual (Sync now in Settings > Database, under the
/// Drive card). Local Tasks/Events (scope tasks only, never
/// Fiction Missions/Quests) are pushed: events to the dedicated
/// calendar, tasks to the dedicated list with activities as
/// subtasks. Google Tasks stores only the due *date* (the hour
/// stays in FluffyHoofs, and in Calendar for events). Completions
/// made in Google Tasks are read back. Deleting locally deletes
/// the Google copy on the next sync (orphan cleanup via the
/// stored id mapping); deleting in Google does not delete
/// locally — the next sync recreates it, so local data is never
/// lost by a Google-side delete.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/settings/data/google_drive_sync.dart';
import 'package:e1547/studio/data/studio_task.dart';

const String googleCalendarAppCreatedScope =
    'https://www.googleapis.com/auth/calendar.app.created';
const String googleTasksScope = 'https://www.googleapis.com/auth/tasks';

/// §328: new calendars/lists are created as FluffyHoofs;
/// an existing FluffyHoof calendar (stored id) or task list
/// (legacy title) is reused, never duplicated.
const String googleSyncCalendarName = 'FluffyHoofs';
const String googleSyncTaskListName = 'FluffyHoofs';
const String googleSyncLegacyName = 'FluffyHoof';

abstract final class GoogleSyncPrefs {
  static const String calendarEnabled = 'googleSyncCalendarEnabled';
  static const String tasksEnabled = 'googleSyncTasksEnabled';
  static const String calendarId = 'googleSyncCalendarId';
  static const String taskListId = 'googleSyncTaskListId';
  static const String mapping = 'googleSyncMapping';
  static const String lastSyncAt = 'googleSyncLastSyncAt';
  static const String grantedScopes = 'googleSyncGrantedScopes';
}

/// Access token for one scope; [forceRefresh] re-authorizes once
/// after a 401 (Android) or refreshes the desktop token.
typedef GoogleScopedTokenProvider =
    Future<String> Function(String scope, {bool forceRefresh});

/// Local id -> Google id mapping, persisted in preferences
/// (excluded from backup bundles).
class GoogleSyncMapping {
  GoogleSyncMapping({
    Map<String, String>? events,
    Map<String, String>? tasks,
    Map<String, String>? subtasks,
  }) : events = events ?? {},
       tasks = tasks ?? {},
       subtasks = subtasks ?? {};

  factory GoogleSyncMapping.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return GoogleSyncMapping();
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return GoogleSyncMapping();
      Map<String, String> read(String key) {
        final Object? value = decoded[key];
        if (value is! Map) return {};
        return {
          for (final MapEntry<dynamic, dynamic> e in value.entries)
            e.key.toString(): e.value.toString(),
        };
      }

      return GoogleSyncMapping(
        events: read('events'),
        tasks: read('tasks'),
        subtasks: read('subtasks'),
      );
    } on FormatException {
      return GoogleSyncMapping();
    }
  }

  /// StudioTask id -> Google Calendar event id.
  final Map<String, String> events;

  /// StudioTask id -> Google Tasks task id.
  final Map<String, String> tasks;

  /// '<taskId>:<activityIndex>' -> Google Tasks subtask id.
  final Map<String, String> subtasks;

  String toJsonString() =>
      jsonEncode({'events': events, 'tasks': tasks, 'subtasks': subtasks});
}

class GoogleSyncResult {
  GoogleSyncResult({required this.mapping, this.calendarId, this.taskListId});

  final GoogleSyncMapping mapping;
  String? calendarId;
  String? taskListId;
  int created = 0;
  int updated = 0;
  int deleted = 0;
  int skippedNoDate = 0;

  /// Local task ids completed in Google Tasks (read back).
  final List<int> pulledDoneTaskIds = [];

  /// Local task id -> activity indexes completed in Google.
  final Map<int, List<int>> pulledDoneActivities = {};
  final List<String> warnings = [];

  String get summary =>
      'Google sync done: $created created, $updated updated, '
      '$deleted deleted'
      '${skippedNoDate == 0 ? '' : ', $skippedNoDate event(s) without a date skipped'}'
      '${pulledDoneTaskIds.isEmpty ? '' : ', ${pulledDoneTaskIds.length} completion(s) read back from Google Tasks'}'
      '.${warnings.isEmpty ? '' : ' ${warnings.join(' ')}'}';
}

/// Calendar event body for one local event (§310). Pure so tests
/// can pin the shape: all-day when the due date has no time,
/// otherwise one hour; reminder override when `reminderAt` is
/// before the start.
Map<String, Object?> googleCalendarEventBody(StudioTask task) {
  final DateTime start = (task.dueDate ?? task.reminderAt)!;
  final bool allDay = start.hour == 0 && start.minute == 0;
  String dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
  final List<String> description = [
    if (task.eventTypeLabel.isNotEmpty) task.eventTypeLabel,
    if (task.notes.trim().isNotEmpty) task.notes.trim(),
    if (task.attendees.isNotEmpty)
      'Attendees: ${task.attendees.map((a) => a.name).join(', ')}',
    if (task.effectiveDone) 'Marked done in FluffyHoofs.',
    'Synced from FluffyHoofs Tasks / Events.',
  ];
  final DateTime? reminder = task.reminderAt;
  final int? reminderMinutes = reminder != null && reminder.isBefore(start)
      ? start.difference(reminder).inMinutes.clamp(0, 40320)
      : null;
  return {
    'summary': task.title,
    'location': task.location,
    'description': description.join('\n\n'),
    'start': allDay
        ? {'date': dateOnly(start)}
        : {'dateTime': start.toUtc().toIso8601String()},
    'end': allDay
        ? {'date': dateOnly(start.add(const Duration(days: 1)))}
        : {
            'dateTime': start
                .add(const Duration(hours: 1))
                .toUtc()
                .toIso8601String(),
          },
    'extendedProperties': {
      'private': {'fluffyhoofId': '${task.id}'},
    },
    if (reminderMinutes != null)
      'reminders': {
        'useDefault': false,
        'overrides': [
          {'method': 'popup', 'minutes': reminderMinutes},
        ],
      },
  };
}

/// Google Tasks body for one local task or activity. Google
/// stores only the due date; the time of day is dropped there
/// (it stays in FluffyHoofs).
Map<String, Object?> googleTaskBody({
  required String title,
  String notes = '',
  DateTime? dueDate,
  required bool done,
}) => {
  'title': title,
  if (notes.trim().isNotEmpty) 'notes': notes.trim(),
  if (dueDate != null)
    'due': DateTime.utc(
      dueDate.year,
      dueDate.month,
      dueDate.day,
    ).toIso8601String(),
  'status': done ? 'completed' : 'needsAction',
  if (done) 'completed': DateTime.now().toUtc().toIso8601String(),
};

class GoogleCalendarTasksClient {
  GoogleCalendarTasksClient({required this.tokenForScope, Dio? dio})
    : _dio = dio ?? Dio();

  final GoogleScopedTokenProvider tokenForScope;
  final Dio _dio;

  static const String _calendarBase = 'https://www.googleapis.com/calendar/v3';
  static const String _tasksBase = 'https://tasks.googleapis.com/tasks/v1';

  Future<Response<List<int>>> _request(
    String scope,
    String method,
    String url, {
    Map<String, Object?>? jsonBody,
    bool retryOn401 = true,
  }) async {
    final String token = await tokenForScope(scope);
    try {
      final Response<List<int>> response = await _dio.request<List<int>>(
        url,
        data: jsonBody == null ? null : utf8.encode(jsonEncode(jsonBody)),
        options: Options(
          method: method,
          responseType: ResponseType.bytes,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {
            'Authorization': 'Bearer $token',
            if (jsonBody != null)
              'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
      );
      if (response.statusCode == 401 && retryOn401) {
        await tokenForScope(scope, forceRefresh: true);
        return await _request(
          scope,
          method,
          url,
          jsonBody: jsonBody,
          retryOn401: false,
        );
      }
      return response;
    } on DioException catch (e) {
      throw GoogleDriveSyncException(
        'Google $method failed: ${e.type.name}'
        '${e.response?.statusCode != null ? ' (HTTP ${e.response!.statusCode})' : ''}.',
      );
    }
  }

  Map<String, dynamic> _expectJson(
    Response<List<int>> response,
    String what,
    Set<int> ok,
  ) {
    final int status = response.statusCode ?? 0;
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.data ?? const []));
    } on Object {
      decoded = null;
    }
    if (!ok.contains(status)) {
      String detail = '';
      if (decoded is Map && decoded['error'] is Map) {
        detail = (decoded['error'] as Map)['message']?.toString() ?? '';
      }
      throw GoogleDriveSyncException(
        'Google $what failed with HTTP $status'
        '${detail.isEmpty ? '' : ': $detail'}'
        '${status == 401 || status == 403 ? ' (sign in again, and check the Calendar/Tasks APIs are enabled and their scopes added in your Google Cloud project)' : ''}.',
      );
    }
    return decoded is Map ? decoded.cast<String, dynamic>() : {};
  }

  /// The dedicated «FluffyHoofs» calendar: reuse the stored id
  /// when it still answers, otherwise create it (the
  /// `calendar.app.created` scope cannot list other calendars,
  /// so the stored id is the handle; losing it creates a fresh
  /// calendar instead of touching the user's own).
  Future<String> ensureCalendar(String? storedId) async {
    if (storedId != null && storedId.isNotEmpty) {
      final Response<List<int>> existing = await _request(
        googleCalendarAppCreatedScope,
        'GET',
        '$_calendarBase/calendars/${Uri.encodeComponent(storedId)}',
      );
      if (existing.statusCode == 200) return storedId;
    }
    final Map<String, dynamic> created = _expectJson(
      await _request(
        googleCalendarAppCreatedScope,
        'POST',
        '$_calendarBase/calendars',
        jsonBody: {
          'summary': googleSyncCalendarName,
          'description':
              'Events synced from FluffyHoofs Tasks / Events. '
              'Managed by the app; edit events in FluffyHoofs.',
        },
      ),
      'Calendar create',
      const {200, 201},
    );
    final String? id = created['id']?.toString();
    if (id == null || id.isEmpty) {
      throw GoogleDriveSyncException(
        'Google Calendar creation returned no calendar id.',
      );
    }
    return id;
  }

  /// The «FluffyHoofs» task list: stored id, else an existing list
  /// with that title, else create it.
  Future<String> ensureTaskList(String? storedId) async {
    final Map<String, dynamic> lists = _expectJson(
      await _request(googleTasksScope, 'GET', '$_tasksBase/users/@me/lists'),
      'Tasks lists',
      const {200},
    );
    final List<Map<String, dynamic>> items = [
      for (final Object? raw in (lists['items'] as List? ?? const []))
        if (raw is Map) raw.cast<String, dynamic>(),
    ];
    for (final Map<String, dynamic> item in items) {
      if (storedId != null && item['id']?.toString() == storedId) {
        return storedId;
      }
    }
    for (final Map<String, dynamic> item in items) {
      if (item['title']?.toString() == googleSyncTaskListName ||
          item['title']?.toString() == googleSyncLegacyName) {
        return item['id'].toString();
      }
    }
    final Map<String, dynamic> created = _expectJson(
      await _request(
        googleTasksScope,
        'POST',
        '$_tasksBase/users/@me/lists',
        jsonBody: {'title': googleSyncTaskListName},
      ),
      'Tasks list create',
      const {200, 201},
    );
    final String? id = created['id']?.toString();
    if (id == null || id.isEmpty) {
      throw GoogleDriveSyncException(
        'Google Tasks list creation returned no list id.',
      );
    }
    return id;
  }

  Future<List<Map<String, dynamic>>> _listGoogleTasks(String listId) async {
    final List<Map<String, dynamic>> all = [];
    String? pageToken;
    do {
      final Uri uri = Uri.parse('$_tasksBase/lists/$listId/tasks').replace(
        queryParameters: {
          'showCompleted': 'true',
          'showHidden': 'true',
          'maxResults': '100',
          'pageToken': ?pageToken,
        },
      );
      final Map<String, dynamic> page = _expectJson(
        await _request(googleTasksScope, 'GET', uri.toString()),
        'Tasks list',
        const {200},
      );
      for (final Object? raw in (page['items'] as List? ?? const [])) {
        if (raw is Map) all.add(raw.cast<String, dynamic>());
      }
      pageToken = page['nextPageToken']?.toString();
    } while (pageToken != null && pageToken.isNotEmpty);
    return all;
  }

  /// Pushes local events/tasks (scope tasks only) to Google and
  /// reads Google Tasks completions back into [result]. The
  /// caller persists [GoogleSyncResult.mapping] and applies the
  /// pulled completions locally.
  Future<GoogleSyncResult> sync({
    required List<StudioTask> local,
    required GoogleSyncMapping mapping,
    required bool calendarEnabled,
    required bool tasksEnabled,
    String? storedCalendarId,
    String? storedTaskListId,
  }) async {
    final List<StudioTask> rows = local
        .where((t) => !t.isMissionScope && t.id != null)
        .toList();
    final GoogleSyncResult result = GoogleSyncResult(mapping: mapping);
    if (calendarEnabled) {
      result.calendarId = await ensureCalendar(storedCalendarId);
      await _syncEvents(rows, result.calendarId!, result);
    }
    if (tasksEnabled) {
      result.taskListId = await ensureTaskList(storedTaskListId);
      await _syncTasks(rows, result.taskListId!, result);
    }
    return result;
  }

  Future<void> _syncEvents(
    List<StudioTask> rows,
    String calendarId,
    GoogleSyncResult result,
  ) async {
    final String base =
        '$_calendarBase/calendars/${Uri.encodeComponent(calendarId)}/events';
    final Set<String> localIds = {};
    for (final StudioTask task in rows.where((t) => t.isEvent)) {
      localIds.add('${task.id}');
      if (task.dueDate == null && task.reminderAt == null) {
        result.skippedNoDate++;
        continue;
      }
      final Map<String, Object?> body = googleCalendarEventBody(task);
      final String? googleId = result.mapping.events['${task.id}'];
      if (googleId != null) {
        final Response<List<int>> updated = await _request(
          googleCalendarAppCreatedScope,
          'PUT',
          '$base/${Uri.encodeComponent(googleId)}',
          jsonBody: body,
        );
        if (updated.statusCode == 200) {
          result.updated++;
          continue;
        }
        if (updated.statusCode != 404 && updated.statusCode != 410) {
          _expectJson(updated, 'Calendar event update', const {200});
        }
        // Deleted in Google: recreate below (local data wins).
        result.mapping.events.remove('${task.id}');
      }
      final Map<String, dynamic> created = _expectJson(
        await _request(
          googleCalendarAppCreatedScope,
          'POST',
          base,
          jsonBody: body,
        ),
        'Calendar event create',
        const {200, 201},
      );
      result.mapping.events['${task.id}'] = created['id'].toString();
      result.created++;
    }
    // Orphans: deleted locally -> delete the Google copy.
    for (final String localId in result.mapping.events.keys.toList()) {
      if (localIds.contains(localId)) continue;
      final String googleId = result.mapping.events.remove(localId)!;
      final Response<List<int>> deleted = await _request(
        googleCalendarAppCreatedScope,
        'DELETE',
        '$base/${Uri.encodeComponent(googleId)}',
      );
      if (const {200, 204, 404, 410}.contains(deleted.statusCode)) {
        result.deleted++;
      } else {
        result.warnings.add(
          'Could not delete a removed event from Google Calendar '
          '(HTTP ${deleted.statusCode}).',
        );
      }
    }
  }

  Future<void> _syncTasks(
    List<StudioTask> rows,
    String listId,
    GoogleSyncResult result,
  ) async {
    final String base = '$_tasksBase/lists/$listId/tasks';
    final List<Map<String, dynamic>> remote = await _listGoogleTasks(listId);
    final Map<String, Map<String, dynamic>> remoteById = {
      for (final Map<String, dynamic> t in remote)
        if (t['id'] != null) t['id'].toString(): t,
    };
    bool remoteDone(String? googleId) =>
        googleId != null && remoteById[googleId]?['status'] == 'completed';

    final Set<String> localTaskIds = {};
    final Set<String> localSubtaskKeys = {};
    for (final StudioTask task in rows.where((t) => !t.isEvent)) {
      localTaskIds.add('${task.id}');
      // Read back completions before pushing, so a Google-side
      // check is not overwritten by the local unchecked state.
      final String? knownId = result.mapping.tasks['${task.id}'];
      final bool pulledDone = !task.effectiveDone && remoteDone(knownId);
      if (pulledDone) result.pulledDoneTaskIds.add(task.id!);
      final bool done = task.effectiveDone || pulledDone;

      String googleId;
      final Map<String, Object?> body = googleTaskBody(
        title: task.title,
        notes: task.notes,
        dueDate: task.dueDate ?? task.reminderAt,
        done: done,
      );
      if (knownId != null && remoteById.containsKey(knownId)) {
        _expectJson(
          await _request(
            googleTasksScope,
            'PUT',
            '$base/${Uri.encodeComponent(knownId)}',
            jsonBody: {...body, 'id': knownId},
          ),
          'Tasks update',
          const {200},
        );
        googleId = knownId;
        result.updated++;
      } else {
        final Map<String, dynamic> created = _expectJson(
          await _request(googleTasksScope, 'POST', base, jsonBody: body),
          'Tasks create',
          const {200, 201},
        );
        googleId = created['id'].toString();
        result.mapping.tasks['${task.id}'] = googleId;
        result.created++;
      }

      for (int i = 0; i < task.activities.length; i++) {
        final StudioTaskActivity activity = task.activities[i];
        final String key = '${task.id}:$i';
        localSubtaskKeys.add(key);
        final String? knownSubId = result.mapping.subtasks[key];
        final bool subPulled = !activity.done && remoteDone(knownSubId);
        if (subPulled) {
          result.pulledDoneActivities.putIfAbsent(task.id!, () => []).add(i);
        }
        final Map<String, Object?> subBody = googleTaskBody(
          title: activity.title,
          done: activity.done || subPulled,
        );
        if (knownSubId != null && remoteById.containsKey(knownSubId)) {
          _expectJson(
            await _request(
              googleTasksScope,
              'PUT',
              '$base/${Uri.encodeComponent(knownSubId)}',
              jsonBody: {...subBody, 'id': knownSubId},
            ),
            'Tasks subtask update',
            const {200},
          );
          result.updated++;
        } else {
          final Uri uri = Uri.parse(
            base,
          ).replace(queryParameters: {'parent': googleId});
          final Map<String, dynamic> created = _expectJson(
            await _request(
              googleTasksScope,
              'POST',
              uri.toString(),
              jsonBody: subBody,
            ),
            'Tasks subtask create',
            const {200, 201},
          );
          result.mapping.subtasks[key] = created['id'].toString();
          result.created++;
        }
      }
    }
    // Orphans: deleted locally -> delete the Google copy.
    for (final String key in result.mapping.subtasks.keys.toList()) {
      if (localSubtaskKeys.contains(key)) continue;
      final String googleId = result.mapping.subtasks.remove(key)!;
      if (await _deleteGoogleTask(base, googleId)) {
        result.deleted++;
      } else {
        result.warnings.add(
          'Could not delete a removed subtask from Google Tasks.',
        );
      }
    }
    for (final String localId in result.mapping.tasks.keys.toList()) {
      if (localTaskIds.contains(localId)) continue;
      final String googleId = result.mapping.tasks.remove(localId)!;
      if (await _deleteGoogleTask(base, googleId)) {
        result.deleted++;
      } else {
        result.warnings.add(
          'Could not delete a removed task from Google Tasks.',
        );
      }
    }
  }

  Future<bool> _deleteGoogleTask(String base, String googleId) async {
    final Response<List<int>> deleted = await _request(
      googleTasksScope,
      'DELETE',
      '$base/${Uri.encodeComponent(googleId)}',
    );
    return const {200, 204, 404}.contains(deleted.statusCode);
  }
}
