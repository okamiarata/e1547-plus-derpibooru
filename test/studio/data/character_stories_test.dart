import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// The characters-mode writing storage (schema v21): campaigns
/// with their mission bitácora, creation tasks, and stories
/// with chapters and cast. Pure repository tests on an
/// in-memory database — no widgets, no network.
void main() {
  late AppDatabase sqlite;
  late CharacterRepository repository;

  setUp(() {
    sqlite = AppDatabase(NativeDatabase.memory());
    repository = CharacterRepository(database: sqlite);
  });

  tearDown(() => sqlite.close());

  group('CharacterCampaign and CharacterMission', () {
    test('campaigns insert, list, update and delete', () async {
      final int id = await repository.insertCampaign(
        CharacterCampaign(
          name: 'The Starfall Campaign',
          system: 'D&D 5e',
          notes: 'Fridays, 8pm.',
        ),
      );
      final List<CharacterCampaign> campaigns = await repository.allCampaigns();
      expect(campaigns, hasLength(1));
      expect(campaigns.single.name, 'The Starfall Campaign');
      expect(campaigns.single.system, 'D&D 5e');

      await repository.updateCampaign(
        campaigns.single.copyWith(system: 'Pathfinder 2e'),
      );
      expect((await repository.allCampaigns()).single.system, 'Pathfinder 2e');

      await repository.deleteCampaign(id);
      expect(await repository.allCampaigns(), isEmpty);
    });

    test('missions append in order and check off as done', () async {
      final int campaignId = await repository.insertCampaign(
        CharacterCampaign(name: 'Starfall'),
      );
      final int first = await repository.insertMission(
        CharacterMission(campaignId: campaignId, title: 'Find the map'),
      );
      final int second = await repository.insertMission(
        CharacterMission(campaignId: campaignId, title: 'Cross the river'),
      );
      final int third = await repository.insertMission(
        CharacterMission(campaignId: campaignId, title: 'Open the vault'),
      );
      List<CharacterMission> missions = await repository.missionsForCampaign(
        campaignId,
      );
      expect(missions.map((m) => m.title), [
        'Find the map',
        'Cross the river',
        'Open the vault',
      ]);
      expect(missions.map((m) => m.position), [0, 1, 2]);
      expect(missions.every((m) => !m.done), isTrue);

      final CharacterMission loaded = (await repository.missionsForCampaign(
        campaignId,
      ))[1];
      await repository.setMissionDone(loaded, true);
      missions = await repository.missionsForCampaign(campaignId);
      expect(missions[1].done, isTrue);
      expect(missions[0].done, isFalse);
      expect(missions[2].done, isFalse);

      await repository.updateMission(
        missions[0].copyWith(title: 'Find the old map'),
      );
      expect(
        (await repository.missionsForCampaign(campaignId))[0].title,
        'Find the old map',
      );

      await repository.deleteMission(second);
      expect(
        (await repository.missionsForCampaign(campaignId)).map((m) => m.id),
        [first, third],
      );
    });

    test('missions move up and down, and stay put at the ends', () async {
      final int campaignId = await repository.insertCampaign(
        CharacterCampaign(name: 'Starfall'),
      );
      await repository.insertMission(
        CharacterMission(campaignId: campaignId, title: 'One'),
      );
      await repository.insertMission(
        CharacterMission(campaignId: campaignId, title: 'Two'),
      );
      await repository.insertMission(
        CharacterMission(campaignId: campaignId, title: 'Three'),
      );

      List<CharacterMission> missions = await repository.missionsForCampaign(
        campaignId,
      );
      await repository.moveMission(missions[2], up: true);
      missions = await repository.missionsForCampaign(campaignId);
      expect(missions.map((m) => m.title), ['One', 'Three', 'Two']);

      await repository.moveMission(missions[0], up: true);
      expect(
        (await repository.missionsForCampaign(campaignId)).map((m) => m.title),
        ['One', 'Three', 'Two'],
      );

      await repository.moveMission(missions[2], up: false);
      expect(
        (await repository.missionsForCampaign(campaignId)).map((m) => m.title),
        ['One', 'Three', 'Two'],
      );
    });

    test('deleting a campaign deletes its missions', () async {
      final int campaignId = await repository.insertCampaign(
        CharacterCampaign(name: 'Starfall'),
      );
      await repository.insertMission(
        CharacterMission(campaignId: campaignId, title: 'One'),
      );
      await repository.deleteCampaign(campaignId);
      expect(await repository.missionsForCampaign(campaignId), isEmpty);
    });

    test('campaign and mission round-trip through the row', () {
      final CharacterCampaign campaign = CharacterCampaign.fromRow(
        CharacterCampaign(name: 'Starfall', system: 'D&D 5e').toJson(),
      );
      expect(campaign.name, 'Starfall');
      expect(campaign.system, 'D&D 5e');
      final CharacterMission mission = CharacterMission.fromRow(
        CharacterMission(campaignId: 1, title: 'One', done: true).toJson(),
      );
      expect(mission.campaignId, 1);
      expect(mission.done, isTrue);
    });
  });

  group('CharacterCreationTask', () {
    test('tasks insert, list, check off and delete', () async {
      final int characterId = await repository.insert(
        StudioCharacter(name: 'Lena Local'),
      );
      await repository.insertCreationTask(
        CharacterCreationTask(title: 'Finish the ref sheet'),
      );
      final int linked = await repository.insertCreationTask(
        CharacterCreationTask(
          characterId: characterId,
          title: 'Write the backstory',
          dueDate: DateTime(2026, 12, 10),
        ),
      );
      List<CharacterCreationTask> tasks = await repository.allCreationTasks();
      expect(tasks, hasLength(2));
      // Tasks with a due date sort before dateless ones (same
      // order as the studio tasks).
      expect(tasks[0].characterId, characterId);
      expect(tasks[0].title, 'Write the backstory');
      expect(tasks[0].dueDate, DateTime(2026, 12, 10));
      expect(tasks[0].dueOn(DateTime(2026, 12, 10)), isTrue);
      expect(tasks[0].dueOn(DateTime(2026, 12, 11)), isFalse);
      expect(tasks[1].characterId, isNull);

      await repository.setCreationTaskDone(tasks[0], true);
      tasks = await repository.allCreationTasks();
      final CharacterCreationTask backstory = tasks.singleWhere(
        (t) => t.id == linked,
      );
      expect(backstory.done, isTrue);
      expect(
        tasks.singleWhere((t) => t.title == 'Finish the ref sheet').done,
        isFalse,
      );

      await repository.updateCreationTask(
        backstory.copyWith(title: 'Write the full backstory'),
      );
      expect(
        (await repository.allCreationTasks())
            .singleWhere((t) => t.id == linked)
            .title,
        'Write the full backstory',
      );

      await repository.deleteCreationTask(linked);
      expect(await repository.allCreationTasks(), hasLength(1));
    });

    test('creation task round-trips through the row', () {
      final CharacterCreationTask task = CharacterCreationTask.fromRow(
        CharacterCreationTask(
          characterId: 7,
          title: 'Ref sheet',
          done: true,
        ).toJson(),
      );
      expect(task.characterId, 7);
      expect(task.title, 'Ref sheet');
      expect(task.done, isTrue);
    });
  });

  group('CharacterStory, CharacterChapter and cast', () {
    test('stories insert, list, update and delete', () async {
      final int id = await repository.insertStory(
        CharacterStory(title: 'The Long Road', synopsis: 'A journey north.'),
      );
      final List<CharacterStory> stories = await repository.allStories();
      expect(stories, hasLength(1));
      expect(stories.single.title, 'The Long Road');
      expect(stories.single.finished, isFalse);
      expect(stories.single.nsfw, isFalse);

      await repository.updateStory(
        stories.single.copyWith(finished: true, nsfw: true),
      );
      final CharacterStory? loaded = await repository.getStory(id);
      expect(loaded?.finished, isTrue);
      expect(loaded?.nsfw, isTrue);

      await repository.deleteStory(id);
      expect(await repository.allStories(), isEmpty);
      expect(await repository.getStory(id), isNull);
    });

    test('chapters append in order and move up and down', () async {
      final int storyId = await repository.insertStory(
        CharacterStory(title: 'The Long Road'),
      );
      await repository.insertChapter(
        CharacterChapter(
          storyId: storyId,
          title: 'Chapter One',
          body: 'It began.',
        ),
      );
      await repository.insertChapter(
        CharacterChapter(
          storyId: storyId,
          title: 'Chapter Two',
          body: 'It continued.',
        ),
      );
      await repository.insertChapter(
        CharacterChapter(storyId: storyId, title: 'Chapter Three'),
      );
      List<CharacterChapter> chapters = await repository.chaptersForStory(
        storyId,
      );
      expect(chapters.map((c) => c.title), [
        'Chapter One',
        'Chapter Two',
        'Chapter Three',
      ]);
      expect(chapters.map((c) => c.position), [0, 1, 2]);
      expect(chapters[0].body, 'It began.');

      await repository.moveChapter(chapters[2], up: true);
      chapters = await repository.chaptersForStory(storyId);
      expect(chapters.map((c) => c.title), [
        'Chapter One',
        'Chapter Three',
        'Chapter Two',
      ]);

      await repository.updateChapter(
        chapters[0].copyWith(body: 'It began, long ago.'),
      );
      expect(
        (await repository.chaptersForStory(storyId))[0].body,
        'It began, long ago.',
      );

      await repository.deleteChapter(chapters[1].id!);
      expect((await repository.chaptersForStory(storyId)).map((c) => c.title), [
        'Chapter One',
        'Chapter Two',
      ]);
    });

    test(
      'cast adds, de-duplicates, removes and skips deleted characters',
      () async {
        final int storyId = await repository.insertStory(
          CharacterStory(title: 'The Long Road'),
        );
        final int lena = await repository.insert(
          StudioCharacter(name: 'Lena Local'),
        );
        final int faye = await repository.insert(
          StudioCharacter(name: 'Faye F-List', profileSource: 'f-list.net'),
        );
        await repository.addToCast(storyId, lena);
        await repository.addToCast(storyId, faye);
        await repository.addToCast(storyId, lena);
        List<StudioCharacter> cast = await repository.storyCast(storyId);
        expect(cast.map((c) => c.name), ['Lena Local', 'Faye F-List']);

        await repository.removeFromCast(storyId, lena);
        cast = await repository.storyCast(storyId);
        expect(cast.map((c) => c.name), ['Faye F-List']);

        await repository.delete(faye);
        expect(await repository.storyCast(storyId), isEmpty);
      },
    );

    test('deleting a story deletes its chapters and cast', () async {
      final int storyId = await repository.insertStory(
        CharacterStory(title: 'The Long Road'),
      );
      final int lena = await repository.insert(
        StudioCharacter(name: 'Lena Local'),
      );
      await repository.insertChapter(
        CharacterChapter(storyId: storyId, title: 'Chapter One'),
      );
      await repository.addToCast(storyId, lena);
      await repository.deleteStory(storyId);
      expect(await repository.chaptersForStory(storyId), isEmpty);
      expect(await repository.storyCast(storyId), isEmpty);
    });

    test('story and chapter round-trip through the row', () {
      final CharacterStory story = CharacterStory.fromRow(
        CharacterStory(title: 'Road', finished: true, nsfw: true).toJson(),
      );
      expect(story.title, 'Road');
      expect(story.finished, isTrue);
      expect(story.nsfw, isTrue);
      final CharacterChapter chapter = CharacterChapter.fromRow(
        CharacterChapter(storyId: 3, title: 'One', body: 'Text').toJson(),
      );
      expect(chapter.storyId, 3);
      expect(chapter.body, 'Text');
    });
  });
}
