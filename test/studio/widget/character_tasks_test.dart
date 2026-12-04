import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The characters-mode Tasks page: the Creation tab lists the
/// character-creation tasks and the Campaigns tab lists each
/// campaign with its pending-mission bitácora; missions and
/// tasks check off as done.
///
/// No live reads: everything is inserted straight into the
/// in-memory database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository repository;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = CharacterRepository(database: env.sqlite);
    final int lena = await repository.insert(
      StudioCharacter(name: 'Lena Local', species: 'Rabbit'),
    );
    await repository.insertCreationTask(
      CharacterCreationTask(title: 'Finish the ref sheet'),
    );
    await repository.insertCreationTask(
      CharacterCreationTask(characterId: lena, title: 'Write the backstory'),
    );
    final int campaignId = await repository.insertCampaign(
      CharacterCampaign(name: 'The Starfall Campaign', system: 'D&D 5e'),
    );
    await repository.insertMission(
      CharacterMission(campaignId: campaignId, title: 'Find the map'),
    );
    await repository.insertMission(
      CharacterMission(campaignId: campaignId, title: 'Cross the river'),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const CharacterTasksPage()));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('Creation tab lists the creation tasks', (tester) async {
    await pumpPage(tester);
    expect(find.text('Finish the ref sheet'), findsOneWidget);
    expect(find.text('Write the backstory'), findsOneWidget);
    // The linked task names its character.
    expect(find.text('Lena Local'), findsOneWidget);
  });

  testWidgets('checking a creation task off sticks', (tester) async {
    await pumpPage(tester);
    final Finder checkbox = find.byType(Checkbox).first;
    await tester.tap(checkbox);
    await env.settle(tester, animating: true);
    final List<CharacterCreationTask> tasks = await repository
        .allCreationTasks();
    expect(tasks.where((t) => t.done), hasLength(1));
  });

  testWidgets('Campaigns tab shows the campaign and its missions', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.text('Campaigns'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('The Starfall Campaign'), findsOneWidget);
    // The campaign is collapsed at first: expand it. The tab
    // switch slides the page in — make sure the tile is settled
    // on screen before tapping it.
    await tester.ensureVisible(find.text('The Starfall Campaign'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('The Starfall Campaign'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Find the map'), findsOneWidget);
    expect(find.text('Cross the river'), findsOneWidget);
  });

  testWidgets('checking a mission off sticks', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Campaigns'));
    await env.settle(tester, animating: true);
    await tester.ensureVisible(find.text('The Starfall Campaign'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('The Starfall Campaign'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    final Finder checkbox = find.byType(Checkbox).first;
    await tester.tap(checkbox);
    await env.settle(tester, animating: true);
    final List<CharacterCampaign> campaigns = await repository.allCampaigns();
    final List<CharacterMission> missions = await repository
        .missionsForCampaign(campaigns.single.id!);
    expect(missions.where((m) => m.done), hasLength(1));
  });
}
