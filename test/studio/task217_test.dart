import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';

/// §217 (Okami 2026-12-13): a task linked to a request or
/// project gets its activities auto-created from the work's
/// phases, checked in according to the current phase, with
/// the manual check-in locked — it only changes from the
/// request/project, and the task is finished only when the
/// work is Published.
void main() {
  late AppDatabase db;
  late StudioRepository repo;

  setUpAll(initializeTestApp);
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = StudioRepository(database: db);
  });
  tearDown(() => db.close());

  test('phase activities check in by current phase', () {
    List<bool> checked(StudioWorkStatus s) =>
        phaseActivitiesFor(s).map((a) => a.done).toList();
    expect(phaseActivitiesFor(StudioWorkStatus.pending).map((a) => a.title), [
      'Pending',
      'In progress',
      'Done',
      'Delivered',
      'Published',
    ]);
    expect(checked(StudioWorkStatus.pending), [
      false,
      false,
      false,
      false,
      false,
    ]);
    expect(checked(StudioWorkStatus.inProgress), [
      true,
      false,
      false,
      false,
      false,
    ]);
    expect(checked(StudioWorkStatus.done), [true, true, false, false, false]);
    expect(checked(StudioWorkStatus.delivered), [
      true,
      true,
      true,
      false,
      false,
    ]);
    expect(checked(StudioWorkStatus.published), [true, true, true, true, true]);
    expect(
      phaseActivitiesFor(StudioWorkStatus.done).every((a) => a.isPhase),
      isTrue,
    );
  });

  test('linked task follows the work; finished only at Published', () async {
    final int workId = await repo.insertWork(
      StudioWork(
        title: 'Badge',
        kind: StudioWorkKind.project,
        status: StudioWorkStatus.inProgress,
      ),
    );
    // Manual activities/done are replaced by the phases.
    final int taskId = await repo.insertTask(
      StudioTask(
        title: 'Badge task',
        workId: workId,
        done: true,
        activities: const [StudioTaskActivity(title: 'Mine', done: true)],
      ),
    );
    StudioTask task = (await repo.getTask(taskId))!;
    expect(task.activities.length, 5);
    expect(task.activitiesDone, 1);
    expect(task.done, isFalse);
    expect(task.canFinish, isFalse);
    // Manual check-in / finish is locked.
    await expectLater(repo.setTaskDone(task, true), throwsStateError);
    await repo.updateTask(
      task.copyWith(
        done: true,
        activities: [
          for (final StudioTaskActivity a in task.activities)
            a.copyWith(done: true),
        ],
      ),
    );
    task = (await repo.getTask(taskId))!;
    expect(task.activitiesDone, 1);
    expect(task.done, isFalse);

    // Changing the work's status moves the check-ins.
    StudioWork work = (await repo.getWork(workId))!;
    await repo.setWorkStatus(work, StudioWorkStatus.delivered);
    task = (await repo.getTask(taskId))!;
    expect(task.activitiesDone, 3);
    expect(task.done, isFalse);

    // Published: every activity checked, task finished.
    work = (await repo.getWork(workId))!;
    await repo.setWorkStatus(work, StudioWorkStatus.published);
    task = (await repo.getTask(taskId))!;
    expect(task.activitiesDone, 5);
    expect(task.done, isTrue);
    await expectLater(repo.setTaskDone(task, false), throwsStateError);

    // Leaving Published unfinishes it again.
    work = (await repo.getWork(workId))!;
    await repo.updateWork(work.copyWith(status: StudioWorkStatus.done));
    task = (await repo.getTask(taskId))!;
    expect(task.activitiesDone, 2);
    expect(task.done, isFalse);
  });

  test('linked element work counts; unlinking unlocks', () async {
    final int workId = await repo.insertWork(
      StudioWork(title: 'YCH', status: StudioWorkStatus.done),
    );
    final int taskId = await repo.insertTask(
      StudioTask(
        title: 'YCH task',
        linkedItems: [
          StudioTaskLink(kind: 'work', ref: '$workId', title: 'YCH'),
        ],
      ),
    );
    StudioTask task = (await repo.getTask(taskId))!;
    expect(task.linkedWorkId, workId);
    expect(task.activitiesDone, 2);
    expect(task.hasPhaseActivities, isTrue);

    // Unlink: activities stay as a manual, editable snapshot.
    await repo.updateTask(task.copyWith(linkedItems: const []));
    task = (await repo.getTask(taskId))!;
    expect(task.hasPhaseActivities, isFalse);
    expect(task.activities.length, 5);
    expect(task.activitiesDone, 2);
  });
}
