import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';

/// §218 (Okami 2026-12-13): Fiction Missions / Quests, the
/// roleplay counterpart of Tasks / Events — mission tasks
/// and quests as adventures, linking characters, Stories
/// and Lore, on the shared task table/editor logic.
void main() {
  late AppDatabase db;
  late StudioRepository repo;

  setUpAll(initializeTestApp);
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = StudioRepository(database: db);
  });
  tearDown(() => db.close());

  test('missions and tasks are separate scopes', () async {
    expect(db.schemaVersion, 49);
    await repo.insertTask(StudioTask(title: 'Real task'));
    final int missionId = await repo.insertTask(
      StudioTask(
        title: 'Find the star map',
        scope: StudioTaskScope.missions,
        activities: const [StudioTaskActivity(title: 'Ask Juno')],
        linkedItems: const [
          StudioTaskLink(kind: 'character', ref: '1', title: 'Juno'),
          StudioTaskLink(kind: 'story', ref: '2', title: 'Night road'),
          StudioTaskLink(kind: 'lore', ref: '3', title: 'Star map'),
        ],
      ),
    );
    expect((await repo.allTasks()).map((t) => t.title), ['Real task']);
    final List<StudioTask> missions = await repo.allTasks(
      scope: StudioTaskScope.missions,
    );
    expect(missions.map((t) => t.title), ['Find the star map']);
    final StudioTask mission = (await repo.getTask(missionId))!;
    expect(mission.isMissionScope, isTrue);
    expect(mission.isQuest, isFalse);
    expect(mission.linkedItems.map((l) => l.kind), [
      'character',
      'story',
      'lore',
    ]);
    // Activities still gate finishing a mission.
    expect(mission.canFinish, isFalse);
    await expectLater(repo.setTaskDone(mission, true), throwsStateError);
  });

  test('quest type round-trips through event_type', () async {
    final int questId = await repo.insertTask(
      StudioTask(
        title: 'Escort the caravan',
        kind: StudioTaskKind.event,
        scope: StudioTaskScope.missions,
        rawTypeName: StudioQuestType.escort.name,
        location: 'Old road',
      ),
    );
    StudioTask quest = (await repo.getTask(questId))!;
    expect(quest.isQuest, isTrue);
    expect(quest.questType, StudioQuestType.escort);
    expect(quest.eventTypeLabel, 'Escort');
    expect(quest.eventType, isNull);

    await repo.updateTask(
      quest.copyWith(
        rawTypeName: StudioQuestType.other.name,
        eventTypeCustom: 'Treasure hunt',
      ),
    );
    quest = (await repo.getTask(questId))!;
    expect(quest.questType, StudioQuestType.other);
    expect(quest.eventTypeLabel, 'Treasure hunt');
    // Quests never leak into Tasks / Events.
    expect(await repo.allTasks(), isEmpty);
  });

  test('legacy rows without scope read as tasks', () {
    final StudioTask task = StudioTask.fromRow({
      'id': 1,
      'title': 'Old',
      'kind': 'event',
      'event_type': 'meet',
    });
    expect(task.scope, StudioTaskScope.tasks);
    expect(task.eventType, StudioEventType.meet);
    expect(task.eventTypeLabel, 'Meet');
  });
}
