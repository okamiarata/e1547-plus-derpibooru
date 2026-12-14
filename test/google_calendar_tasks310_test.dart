import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/settings/data/google_calendar_tasks.dart';
import 'package:e1547/settings/data/webdav_sync.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory Google Calendar + Tasks behind a fake Dio adapter.
class FakeGoogleAdapter implements HttpClientAdapter {
  final Map<String, Map<String, dynamic>> calendars = {};
  final Map<String, Map<String, dynamic>> events = {};
  final Map<String, Map<String, dynamic>> taskLists = {};
  final Map<String, Map<String, dynamic>> tasks = {};
  final List<String> log = [];
  final List<String> scopesSeen = [];
  int _seq = 0;

  @override
  void close({bool force = false}) {}

  ResponseBody _json(int status, Object body) =>
      ResponseBody.fromBytes(utf8.encode(jsonEncode(body)), status);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final Uri uri = options.uri;
    final String method = options.method;
    log.add('$method ${uri.path}');
    final List<int> body = requestStream == null
        ? const []
        : await requestStream.expand((Uint8List c) => c).toList();
    final Map<String, dynamic> json = body.isEmpty
        ? {}
        : (jsonDecode(utf8.decode(body)) as Map).cast<String, dynamic>();

    // Calendar
    if (method == 'POST' && uri.path == '/calendar/v3/calendars') {
      final String id = 'cal-${_seq++}';
      calendars[id] = {...json, 'id': id};
      return _json(200, calendars[id]!);
    }
    if (method == 'GET' && uri.path.startsWith('/calendar/v3/calendars/')) {
      final List<String> parts = uri.path.split('/');
      if (parts.length == 5) {
        final Map<String, dynamic>? cal = calendars[parts[4]];
        return cal == null
            ? _json(404, {
                'error': {'message': 'not found'},
              })
            : _json(200, cal);
      }
    }
    if (uri.path.contains('/events')) {
      final List<String> parts = uri.path.split('/');
      if (method == 'POST') {
        final String id = 'evt-${_seq++}';
        events[id] = {...json, 'id': id};
        return _json(200, events[id]!);
      }
      final String id = parts.last;
      if (method == 'PUT') {
        if (!events.containsKey(id)) {
          return _json(404, {
            'error': {'message': 'gone'},
          });
        }
        events[id] = {...json, 'id': id};
        return _json(200, events[id]!);
      }
      if (method == 'DELETE') {
        return ResponseBody.fromBytes(
          const [],
          events.remove(id) == null ? 404 : 204,
        );
      }
    }

    // Tasks
    if (uri.path == '/tasks/v1/users/@me/lists') {
      if (method == 'GET') {
        return _json(200, {'items': taskLists.values.toList()});
      }
      if (method == 'POST') {
        final String id = 'list-${_seq++}';
        taskLists[id] = {...json, 'id': id};
        return _json(200, taskLists[id]!);
      }
    }
    if (uri.path.startsWith('/tasks/v1/lists/')) {
      final List<String> parts = uri.path.split('/');
      if (method == 'GET') {
        expect(uri.queryParameters['showCompleted'], 'true');
        return _json(200, {'items': tasks.values.toList()});
      }
      if (method == 'POST') {
        final String id = 'task-${_seq++}';
        tasks[id] = {
          ...json,
          'id': id,
          if (uri.queryParameters['parent'] != null)
            'parent': uri.queryParameters['parent'],
        };
        return _json(200, tasks[id]!);
      }
      final String id = parts.last;
      if (method == 'PUT') {
        tasks[id] = {...tasks[id]!, ...json, 'id': id};
        return _json(200, tasks[id]!);
      }
      if (method == 'DELETE') {
        return ResponseBody.fromBytes(
          const [],
          tasks.remove(id) == null ? 404 : 204,
        );
      }
    }
    return _json(500, {
      'error': {'message': 'unhandled $method ${uri.path}'},
    });
  }
}

void main() {
  test('§310 event/task bodies: all-day, reminder, date-only due', () {
    final StudioTask allDay = StudioTask(
      id: 1,
      title: 'Confuror',
      kind: StudioTaskKind.event,
      dueDate: DateTime(2026, 12, 20),
      location: 'Guadalajara',
    );
    final Map<String, Object?> body = googleCalendarEventBody(allDay);
    expect(body['start'], {'date': '2026-12-20'});
    expect(body['end'], {'date': '2026-12-21'});
    expect(body['location'], 'Guadalajara');

    final StudioTask timed = StudioTask(
      id: 2,
      title: 'Meet',
      kind: StudioTaskKind.event,
      dueDate: DateTime(2026, 12, 20, 18),
      reminderAt: DateTime(2026, 12, 20, 17),
    );
    final Map<String, Object?> timedBody = googleCalendarEventBody(timed);
    expect((timedBody['start'] as Map)['dateTime'], isNotNull);
    expect(timedBody['reminders'], {
      'useDefault': false,
      'overrides': [
        {'method': 'popup', 'minutes': 60},
      ],
    });

    final Map<String, Object?> taskBody = googleTaskBody(
      title: 'Draw',
      dueDate: DateTime(2026, 12, 20, 18, 30),
      done: false,
    );
    // Google Tasks keeps only the date.
    expect(taskBody['due'], '2026-12-20T00:00:00.000Z');
    expect(taskBody['status'], 'needsAction');
  });

  test(
    '§310 sync creates calendar/list, pushes, pulls, cleans orphans',
    () async {
      final FakeGoogleAdapter fake = FakeGoogleAdapter();
      final Dio dio = Dio()..httpClientAdapter = fake;
      final GoogleCalendarTasksClient client = GoogleCalendarTasksClient(
        dio: dio,
        tokenForScope: (String scope, {bool forceRefresh = false}) async {
          fake.scopesSeen.add(scope);
          return 'token';
        },
      );
      final List<StudioTask> local = [
        StudioTask(
          id: 1,
          title: 'Confuror',
          kind: StudioTaskKind.event,
          dueDate: DateTime(2026, 12, 20),
        ),
        StudioTask(id: 2, title: 'No date event', kind: StudioTaskKind.event),
        StudioTask(
          id: 3,
          title: 'Draw badge',
          dueDate: DateTime(2026, 12, 21),
          activities: const [
            StudioTaskActivity(title: 'Sketch'),
            StudioTaskActivity(title: 'Color', done: true),
          ],
        ),
        // Missions scope never syncs.
        StudioTask(
          id: 4,
          title: 'Quest',
          kind: StudioTaskKind.event,
          scope: StudioTaskScope.missions,
          dueDate: DateTime(2026, 12, 22),
        ),
      ];
      final GoogleSyncMapping mapping = GoogleSyncMapping();
      final GoogleSyncResult first = await client.sync(
        local: local,
        mapping: mapping,
        calendarEnabled: true,
        tasksEnabled: true,
      );
      expect(first.calendarId, isNotNull);
      expect(first.taskListId, isNotNull);
      expect(first.skippedNoDate, 1);
      expect(fake.events.length, 1);
      expect(fake.tasks.length, 3); // task + 2 subtasks
      expect(fake.tasks.values.where((t) => t['parent'] != null).length, 2);
      expect(fake.scopesSeen, contains(googleCalendarAppCreatedScope));
      expect(fake.scopesSeen, contains(googleTasksScope));
      // Mapping survives a prefs roundtrip.
      final GoogleSyncMapping restored = GoogleSyncMapping.fromJsonString(
        mapping.toJsonString(),
      );
      expect(restored.events, mapping.events);
      expect(restored.tasks, mapping.tasks);

      // Complete the task + first subtask in Google, delete the
      // event locally: next sync pulls completions and deletes the
      // orphaned Google event instead of recreating it.
      final String googleTaskId = mapping.tasks['3']!;
      fake.tasks[googleTaskId]!['status'] = 'completed';
      fake.tasks[mapping.subtasks['3:0']]!['status'] = 'completed';
      final GoogleSyncResult second = await client.sync(
        local: local.where((t) => t.id != 1).toList(),
        mapping: mapping,
        calendarEnabled: true,
        tasksEnabled: true,
        storedCalendarId: first.calendarId,
        storedTaskListId: first.taskListId,
      );
      expect(second.pulledDoneTaskIds, [3]);
      expect(second.pulledDoneActivities[3], [0]);
      expect(fake.events, isEmpty);
      expect(mapping.events, isEmpty);
      // No duplicate calendar/list on the second sync.
      expect(fake.calendars.length, 1);
      expect(fake.taskLists.length, 1);
    },
  );

  test('§310 sync prefs never enter a backup bundle', () {
    final Map<String, Object?> kept = sanitizePreferences({
      GoogleSyncPrefs.calendarId: 'cal-1',
      GoogleSyncPrefs.mapping: '{}',
      GoogleSyncPrefs.calendarEnabled: true,
      'theme': 'narinder',
    });
    expect(kept.keys, ['theme']);
  });
}
