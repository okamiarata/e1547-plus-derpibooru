import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late StudioRepository repo;
  late NotificationCenterRepository center;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = StudioRepository(database: db);
    center = NotificationCenterRepository(database: db);
  });
  tearDown(() => db.close());

  test('§171 schema v38: task/event kind, notify, location persist', () async {
    expect(db.schemaVersion, 49); // bumped by §202–§203
    final id = await repo.insertTask(
      StudioTask(
        title: 'Con',
        kind: StudioTaskKind.event,
        notify: true,
        location: 'CDMX',
        dueDate: DateTime(2026, 12, 20),
        reminderAt: DateTime(2026, 12, 19, 9),
      ),
    );
    final saved = await repo.getTask(id);
    expect(saved!.isEvent, isTrue);
    expect(saved.notify, isTrue);
    expect(saved.location, 'CDMX');
    // Legacy-shaped row (no kind) reads as a plain task.
    expect(StudioTask.fromRow({'title': 'x'}).kind, StudioTaskKind.task);
  });

  test('§185 event type persists; other keeps custom; task clears', () async {
    final id = await repo.insertTask(
      StudioTask(
        title: 'Bazaar day',
        kind: StudioTaskKind.event,
        eventType: StudioEventType.bazaar,
      ),
    );
    expect((await repo.getTask(id))!.eventType, StudioEventType.bazaar);
    expect((await repo.getTask(id))!.eventTypeLabel, 'Bazaar');
    final other = await repo.insertTask(
      StudioTask(
        title: 'Custom',
        kind: StudioTaskKind.event,
        eventType: StudioEventType.other,
        eventTypeCustom: 'Fursuit walk',
      ),
    );
    expect((await repo.getTask(other))!.eventTypeLabel, 'Fursuit walk');
    // A plain task never carries an event type.
    final plain = await repo.insertTask(
      StudioTask(title: 'Plain', eventType: StudioEventType.meet),
    );
    expect((await repo.getTask(plain))!.eventType, isNull);
    // Legacy row without event_type reads as no type.
    expect(StudioTask.fromRow({'title': 'x'}).eventType, isNull);
  });

  test('§186 per-item custom audio persists; channel per sound', () async {
    final id = await repo.insertTask(
      StudioTask(
        title: 'Con',
        kind: StudioTaskKind.event,
        notify: true,
        notificationSoundPath: '/storage/emulated/0/Music/chime.mp3',
      ),
    );
    expect(
      (await repo.getTask(id))!.notificationSoundPath,
      '/storage/emulated/0/Music/chime.mp3',
    );
    expect(
      TaskNotificationService.channelIdForSound(''),
      TaskNotificationService.channelId,
    );
    final a = TaskNotificationService.channelIdForSound('/a/chime.mp3');
    expect(a, TaskNotificationService.channelIdForSound('/a/chime.mp3'));
    expect(a, isNot(TaskNotificationService.channelIdForSound('/b/chime.mp3')));
    expect(a, startsWith('${TaskNotificationService.channelId}_'));
  });

  test(
    '§187 hover cover + linked elements persist; legacy reads empty',
    () async {
      final id = await repo.insertTask(
        StudioTask(
          title: 'Expo day',
          kind: StudioTaskKind.event,
          cover: NoteImage.url('https://example.com/hover.png'),
          linkedItems: const [
            StudioTaskLink(kind: 'character', ref: '7', title: 'Okami'),
            StudioTaskLink(
              kind: 'link',
              ref: 'https://example.com',
              title: 'Site',
            ),
          ],
        ),
      );
      final saved = await repo.getTask(id);
      expect(saved!.cover, NoteImage.url('https://example.com/hover.png'));
      expect(saved.linkedItems.length, 2);
      expect(saved.linkedItems.first.label, 'Character');
      // Clearing the cover really clears it.
      await repo.updateTask(
        StudioTask(id: id, title: 'Expo day', linkedItems: saved.linkedItems),
      );
      expect((await repo.getTask(id))!.cover, isNull);
      expect((await repo.getTask(id))!.linkedItems.length, 2);
      // Legacy row without cover/linked_items.
      final legacy = StudioTask.fromRow({'title': 'x'});
      expect(legacy.cover, isNull);
      expect(legacy.linkedItems, isEmpty);
      // Single-item calendar export (Add to calendar button).
      final ics = exportIcs([
        StudioTask(
          title: 'Expo day',
          kind: StudioTaskKind.event,
          dueDate: DateTime.utc(2026, 12, 20, 15),
        ),
      ]);
      expect(ics, contains('BEGIN:VEVENT'));
      expect(parseIcs(ics).single.title, 'Expo day');
    },
  );

  test('§171 reminds this week by closeness, overdue first, no done', () {
    final now = DateTime(2026, 12, 12, 12);
    StudioTask t(String title, DateTime at, {bool done = false}) =>
        StudioTask(title: title, dueDate: at, done: done);
    final reminds = remindsThisWeek([
      t('later', DateTime(2026, 12, 18)),
      t('overdue', DateTime(2026, 12, 10)),
      t('today', DateTime(2026, 12, 12, 18)),
      t('done', DateTime(2026, 12, 13), done: true),
      t('next month', DateTime(2027, 1, 5)),
      StudioTask(title: 'no date'),
    ], now: now);
    expect(reminds.map((e) => e.title), ['overdue', 'today', 'later']);
    expect(remindBucket(reminds[0], now: now), 'Overdue');
    expect(remindBucket(reminds[1], now: now), 'Today');
    expect(remindBucket(reminds[2], now: now), 'This week');
  });

  test('§171 opt-in gate: global AND per-item notify required', () {
    final task = StudioTask(
      title: 'x',
      notify: true,
      reminderAt: DateTime(2026, 12, 13),
    );
    expect(shouldNotifyTask(globalEnabled: false, task: task), isFalse);
    expect(shouldNotifyTask(globalEnabled: true, task: task), isTrue);
    expect(
      shouldNotifyTask(globalEnabled: true, task: task.copyWith(notify: false)),
      isFalse,
    );
    expect(
      shouldNotifyTask(globalEnabled: true, task: task.copyWith(done: true)),
      isFalse,
    );
  });

  test('§171 centre log + notify registry; tags refused here', () async {
    await center.log(
      NotificationLogEntry(
        kind: NotifyKind.update,
        title: 'FluffyHoofs update',
        body: 'newest',
        createdAt: DateTime(2026, 12, 12),
      ),
    );
    expect(await center.unreadCount(), 1);
    await center.markAllRead();
    expect(await center.unreadCount(), 0);
    expect((await center.entries()).single.kind, NotifyKind.update);

    await center.setSubscription(
      const NotifySubscription(kind: NotifyKind.artist, key: 'someone'),
    );
    await center.setSubscription(
      const NotifySubscription(kind: NotifyKind.feed, key: 'https://x/feed'),
    );
    expect(await center.isSubscribed(NotifyKind.artist, 'someone'), isTrue);
    await center.setSubscription(
      const NotifySubscription(
        kind: NotifyKind.artist,
        key: 'someone',
        enabled: false,
      ),
    );
    expect(await center.isSubscribed(NotifyKind.artist, 'someone'), isFalse);
    expect((await center.subscriptions()).length, 2);
    await expectLater(
      center.setSubscription(
        const NotifySubscription(kind: NotifyKind.tag, key: 'wolf'),
      ),
      throwsArgumentError,
    );
  });

  test('§171 ics export/import round-trip, dedupe by UID', () async {
    final tasks = [
      StudioTask(
        id: 1,
        title: 'Meet, greet; yes',
        notes: 'line1\nline2',
        kind: StudioTaskKind.event,
        location: 'Park',
        dueDate: DateTime.utc(2026, 12, 20, 15),
        externalUid: 'evt-1@x',
      ),
      StudioTask(
        id: 2,
        title: 'Draw',
        dueDate: DateTime.utc(2026, 12, 21, 10),
        done: true,
        externalUid: 'todo-1@x',
      ),
    ];
    final parsed = parseIcs(exportIcs(tasks));
    expect(parsed.length, 2);
    expect(parsed[0].isEvent, isTrue);
    expect(parsed[0].title, 'Meet, greet; yes');
    expect(parsed[0].notes, 'line1\nline2');
    expect(parsed[0].location, 'Park');
    expect(parsed[1].done, isTrue);

    expect(await repo.importCalendarTasks(parsed), 2);
    expect(await repo.importCalendarTasks(parsed), 0);
    expect((await repo.allTasks()).length, 2);

    // Foreign calendar: folded line, date-only, TZID param.
    final foreign = parseIcs(
      'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:a@b\r\n'
      'DTSTART;VALUE=DATE:20261225\r\nSUMMARY:Long ti\r\n tle here\r\n'
      'END:VEVENT\r\nEND:VCALENDAR',
    );
    expect(foreign.single.title, 'Long title here');
    expect(foreign.single.dueDate, DateTime(2026, 12, 25));
  });

  test('§171 drawer: Tasks / Events global, Reminds+Notifications last', () {
    final paths = rootDestintations.map((d) => d.path).toList();
    final names = {
      for (final d in rootDestintations)
        if (d is NamedRouterDrawerDestination) d.path: d.name,
    };
    expect(names['/tasks'], 'Tasks / Events');
    expect(paths.sublist(paths.length - 2), ['/reminds', '/notifications']);
  });
}
