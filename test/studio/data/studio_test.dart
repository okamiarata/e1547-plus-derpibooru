import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StudioWork', () {
    test('round-trips through the database row', () {
      final StudioWork work = StudioWork(
        title: 'Twilight portrait',
        requester: 'Luna',
        description: 'Twilight Sparkle, lavender palette.',
        tags: const ['twilight_sparkle', 'portrait'],
        urgency: StudioWorkUrgency.high,
        technique: 'Digital illustration',
        dueDate: DateTime(2026, 12, 20),
        status: StudioWorkStatus.inProgress,
      );
      final StudioWork restored = StudioWork.fromRow(work.toJson());
      expect(restored.title, 'Twilight portrait');
      expect(restored.kind, StudioWorkKind.request);
      expect(restored.requester, 'Luna');
      expect(restored.description, 'Twilight Sparkle, lavender palette.');
      expect(restored.tags, ['twilight_sparkle', 'portrait']);
      expect(restored.urgency, StudioWorkUrgency.high);
      expect(restored.technique, 'Digital illustration');
      expect(restored.dueDate, DateTime(2026, 12, 20));
      expect(restored.status, StudioWorkStatus.inProgress);
      expect(restored.isOpen, isTrue);
      expect(restored.isFinished, isFalse);
    });

    test('dueOn compares calendar days only', () {
      final StudioWork work = StudioWork(
        title: 'A',
        dueDate: DateTime(2026, 12, 20, 15, 30),
      );
      expect(work.dueOn(DateTime(2026, 12, 20, 9)), isTrue);
      expect(work.dueOn(DateTime(2026, 12, 21)), isFalse);
      expect(StudioWork(title: 'B').dueOn(DateTime(2026, 12, 20)), isFalse);
    });

    test('done means finished', () {
      expect(
        StudioWork(title: 'A', status: StudioWorkStatus.done).isFinished,
        isTrue,
      );
      expect(
        StudioWork(title: 'A', status: StudioWorkStatus.delivered).isFinished,
        isFalse,
      );
      expect(StudioWork(title: 'A').isOpen, isTrue);
    });

    test('tolerates malformed tags JSON and unknown names', () {
      final StudioWork work = StudioWork.fromRow({
        'id': 1,
        'title': 'Test',
        'kind': 'mystery',
        'tags': 'not json',
        'urgency': 'extreme',
        'status': 'gone',
      });
      expect(work.kind, StudioWorkKind.request);
      expect(work.urgency, StudioWorkUrgency.medium);
      expect(work.status, StudioWorkStatus.pending);
      expect(work.tags, isEmpty);
    });
  });

  group('StudioReference', () {
    test('round-trips through the database row', () {
      final StudioReference reference = StudioReference(
        title: 'Pose sheet',
        kind: StudioReferenceKind.file,
        path: '123_pose.png',
        note: 'Use the sitting pose.',
        workId: 7,
      );
      final StudioReference restored = StudioReference.fromRow(
        reference.toJson(),
      );
      expect(restored.title, 'Pose sheet');
      expect(restored.kind, StudioReferenceKind.file);
      expect(restored.isLocal, isTrue);
      expect(restored.path, '123_pose.png');
      expect(restored.note, 'Use the sitting pose.');
      expect(restored.workId, 7);
      expect(StudioReference(title: 'L').isLocal, isFalse);
    });
  });

  group('StudioNote', () {
    test('round-trips through the database row', () {
      final StudioNote note = StudioNote(
        title: 'Palette idea',
        body: 'Lavender + pink, like the icon.',
        workId: 3,
      );
      final StudioNote restored = StudioNote.fromRow(note.toJson());
      expect(restored.title, 'Palette idea');
      expect(restored.body, 'Lavender + pink, like the icon.');
      expect(restored.workId, 3);
    });
  });

  group('PublishedWorkMark', () {
    test('round-trips through the database row', () {
      final PublishedWorkMark mark = PublishedWorkMark(
        host: 'derpibooru.org',
        postId: 3942193,
        kind: PublishedWorkKind.commission,
      );
      final PublishedWorkMark restored = PublishedWorkMark.fromRow(
        mark.toJson(),
      );
      expect(restored.host, 'derpibooru.org');
      expect(restored.postId, 3942193);
      expect(restored.kind, PublishedWorkKind.commission);
      expect(PublishedWorkKind.fromName('nope'), isNull);
    });
  });

  group('StudioTask', () {
    test('round-trips through the database row', () {
      final StudioTask task = StudioTask(
        title: 'Buy paper',
        notes: 'Watercolor paper, A3.',
        dueDate: DateTime(2026, 12, 10),
        reminderAt: DateTime(2026, 12, 9, 18),
        workId: 2,
      );
      final StudioTask restored = StudioTask.fromRow(task.toJson());
      expect(restored.title, 'Buy paper');
      expect(restored.notes, 'Watercolor paper, A3.');
      expect(restored.dueDate, DateTime(2026, 12, 10));
      expect(restored.reminderAt, DateTime(2026, 12, 9, 18));
      expect(restored.done, isFalse);
      expect(restored.workId, 2);
      expect(restored.dueOn(DateTime(2026, 12, 10)), isTrue);
    });

    test('a past reminder on an open task is due', () {
      final DateTime past = DateTime.now().subtract(const Duration(hours: 1));
      expect(StudioTask(title: 'A', reminderAt: past).isReminderDue, isTrue);
      expect(
        StudioTask(title: 'A', reminderAt: past, done: true).isReminderDue,
        isFalse,
      );
      expect(
        StudioTask(
          title: 'A',
          reminderAt: DateTime.now().add(const Duration(hours: 1)),
        ).isReminderDue,
        isFalse,
      );
      expect(StudioTask(title: 'A').isReminderDue, isFalse);
    });
  });

  group('StudioRepository', () {
    late AppDatabase sqlite;
    late StudioRepository repository;

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = StudioRepository(database: sqlite);
    });

    tearDown(() => sqlite.close());

    test('works: insert, get, update, delete, filter by kind', () async {
      final int requestId = await repository.insertWork(
        StudioWork(title: 'Commission'),
      );
      final int projectId = await repository.insertWork(
        StudioWork(title: 'Comic', kind: StudioWorkKind.project),
      );
      expect((await repository.getWork(requestId))?.title, 'Commission');
      expect(
        (await repository.allWorks(kinds: [StudioWorkKind.project])).length,
        1,
      );
      expect(
        (await repository.allWorks(kinds: [StudioWorkKind.request])).length,
        1,
      );
      expect((await repository.allWorks()).length, 2);

      await repository.updateWork(
        (await repository.getWork(
          requestId,
        ))!.copyWith(status: StudioWorkStatus.inProgress),
      );
      expect(
        (await repository.getWork(requestId))?.status,
        StudioWorkStatus.inProgress,
      );

      await repository.deleteWork(projectId);
      expect(await repository.getWork(projectId), isNull);
      expect((await repository.allWorks()).length, 1);
    });

    test('works: finished list follows the done status', () async {
      final int id = await repository.insertWork(StudioWork(title: 'W'));
      expect(await repository.finishedWorks(), isEmpty);
      final StudioWork work = (await repository.getWork(id))!;
      await repository.setWorkStatus(work, StudioWorkStatus.done);
      expect((await repository.finishedWorks()).length, 1);
      await repository.setWorkStatus(work, StudioWorkStatus.delivered);
      expect(await repository.finishedWorks(), isEmpty);
    });

    test('works: deleting a work deletes its linked items', () async {
      final int workId = await repository.insertWork(
        StudioWork(title: 'W', kind: StudioWorkKind.project),
      );
      await repository.insertReference(
        StudioReference(
          title: 'R',
          path: 'https://example.com',
          workId: workId,
        ),
      );
      await repository.insertNote(
        StudioNote(title: 'N', body: 'x', workId: workId),
      );
      await repository.insertTask(StudioTask(title: 'T', workId: workId));
      expect((await repository.allReferences(workId: workId)).length, 1);
      expect((await repository.allNotes(workId: workId)).length, 1);

      await repository.deleteWork(workId);
      expect(await repository.allReferences(workId: workId), isEmpty);
      expect(await repository.allNotes(workId: workId), isEmpty);
      expect(
        (await repository.allTasks()).where((task) => task.workId == workId),
        isEmpty,
      );
    });

    test('references and notes filter by linked work', () async {
      final int first = await repository.insertWork(StudioWork(title: 'First'));
      await repository.insertWork(
        StudioWork(title: 'Second', kind: StudioWorkKind.project),
      );
      await repository.insertReference(
        StudioReference(title: 'R1', path: 'https://a.example', workId: first),
      );
      await repository.insertReference(
        StudioReference(title: 'R2', path: 'https://b.example'),
      );
      await repository.insertNote(StudioNote(title: 'N1', workId: first));
      expect((await repository.allReferences(workId: first)).length, 1);
      expect((await repository.allReferences()).length, 2);
      expect((await repository.allNotes(workId: first)).length, 1);
      expect((await repository.allNotes()).length, 1);
    });

    test('published marks: set, get, all, clear', () async {
      expect(await repository.getMark('derpibooru.org', 1), isNull);
      await repository.setMark(
        'derpibooru.org',
        1,
        PublishedWorkKind.commission,
      );
      await repository.setMark('derpibooru.org', 2, PublishedWorkKind.artwork);
      await repository.setMark('e621.net', 1, PublishedWorkKind.artwork);
      expect(
        (await repository.getMark('derpibooru.org', 1))?.kind,
        PublishedWorkKind.commission,
      );
      final Map<int, PublishedWorkKind> marks = await repository.allMarks(
        'derpibooru.org',
      );
      expect(marks, {
        1: PublishedWorkKind.commission,
        2: PublishedWorkKind.artwork,
      });
      // Re-marking replaces the kind.
      await repository.setMark('derpibooru.org', 1, PublishedWorkKind.artwork);
      expect(
        (await repository.getMark('derpibooru.org', 1))?.kind,
        PublishedWorkKind.artwork,
      );
      await repository.clearMark('derpibooru.org', 1);
      expect(await repository.getMark('derpibooru.org', 1), isNull);
    });

    test('published marks canonicalize www host spelling', () async {
      await repository.setMark('www.pixiv.net', 123, PublishedWorkKind.artwork);
      expect(
        (await repository.getMark('pixiv.net', 123))?.kind,
        PublishedWorkKind.artwork,
      );
      expect(await repository.allMarks('https://www.pixiv.net'), {
        123: PublishedWorkKind.artwork,
      });
      await repository.clearMark('pixiv.net', 123);
      expect(await repository.getMark('www.pixiv.net', 123), isNull);
    });

    test('tasks: insert, update, set done, delete', () async {
      final int id = await repository.insertTask(
        StudioTask(title: 'Buy paper', dueDate: DateTime(2026, 12, 10)),
      );
      expect((await repository.getTask(id))?.done, isFalse);
      await repository.setTaskDone((await repository.getTask(id))!, true);
      expect((await repository.getTask(id))?.done, isTrue);
      await repository.updateTask(
        (await repository.getTask(id))!.copyWith(title: 'Buy paper (A3)'),
      );
      expect((await repository.getTask(id))?.title, 'Buy paper (A3)');
      await repository.deleteTask(id);
      expect(await repository.getTask(id), isNull);
    });

    test('activity: writes are logged, clear empties the log', () async {
      expect(await repository.allActivity(), isEmpty);
      final int workId = await repository.insertWork(
        StudioWork(title: 'Logged work'),
      );
      await repository.setWorkStatus(
        (await repository.getWork(workId))!,
        StudioWorkStatus.done,
      );
      await repository.insertNote(StudioNote(title: 'Logged note'));
      final List<StudioActivity> activity = await repository.allActivity();
      expect(activity.length, 3);
      // Newest first.
      expect(activity.first.section, 'note');
      expect(activity.first.action, 'created');
      expect(activity.first.target, 'Logged note');
      expect(
        activity.map((entry) => entry.action),
        containsAll(['created', 'status']),
      );
      await repository.clearActivity();
      expect(await repository.allActivity(), isEmpty);
    });

    test(
      'activity: contacts, custom types and categories are logged',
      () async {
        final ContactRepository contacts = ContactRepository(database: sqlite);
        final int contactId = await contacts.insert(Contact(name: 'Logged'));
        await contacts.update(
          (await contacts.get(contactId))!.copyWith(name: 'Logged v2'),
        );
        await contacts.delete(contactId);

        await repository.insertCustomType('Animated YCH');
        await repository.insertCustomType('animated ych');
        await repository.deleteCustomType('Animated YCH');

        await repository.insertMaterialCategory('Paper');
        await repository.insertMaterialCategory('paper');
        await repository.renameMaterialCategory('Paper', 'Papers');
        await repository.deleteMaterialCategory('Papers');

        final List<StudioActivity> activity = await repository.allActivity();
        expect(
          activity.map((entry) => (entry.section, entry.action, entry.target)),
          containsAll([
            ('contact', 'created', 'Logged'),
            ('contact', 'updated', 'Logged v2'),
            ('contact', 'deleted', 'Logged v2'),
            ('custom-type', 'created', 'Animated YCH'),
            ('custom-type', 'deleted', 'Animated YCH'),
            ('material-category', 'created', 'Paper'),
            ('material-category', 'updated', 'Papers'),
            ('material-category', 'deleted', 'Papers'),
          ]),
        );
        // Duplicate inserts are no-ops and log nothing.
        expect(activity.where((entry) => entry.action == 'created').length, 3);
      },
    );

    test('version bumps on every write', () async {
      final int before = StudioRepository.version.value;
      final int id = await repository.insertWork(StudioWork(title: 'V'));
      expect(StudioRepository.version.value, before + 1);
      await repository.updateWork(
        (await repository.getWork(id))!.copyWith(title: 'V2'),
      );
      expect(StudioRepository.version.value, before + 2);
      await repository.deleteWork(id);
      expect(StudioRepository.version.value, before + 3);
    });
  });
}
