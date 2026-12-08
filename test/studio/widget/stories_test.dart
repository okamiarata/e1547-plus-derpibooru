import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The Stories list and detail: stories filter by finished /
/// unfinished and SFW / NSFW, the detail shows the chapters in
/// reading order and the cast, and NSFW stories hide while the
/// app's NSFW filter is on.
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
    final int faye = await repository.insert(
      StudioCharacter(name: 'Faye F-List', profileSource: 'f-list.net'),
    );
    final int roadId = await repository.insertStory(
      CharacterStory(
        title: 'The Long Road',
        synopsis: 'A journey north.',
        finished: true,
      ),
    );
    await repository.insertChapter(
      CharacterChapter(
        storyId: roadId,
        title: 'Chapter One',
        body: 'It began.',
      ),
    );
    await repository.insertChapter(
      CharacterChapter(
        storyId: roadId,
        title: 'Chapter Two',
        body: 'It continued.',
      ),
    );
    await repository.addToCast(roadId, lena);
    await repository.addToCast(roadId, faye);
    await repository.insertStory(
      CharacterStory(title: 'Midnight Pact', nsfw: true),
    );
    await repository.insertStory(CharacterStory(title: 'A New Dawn'));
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
    await tester.pumpWidget(wrap(const StoriesPage()));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('Stories list shows every story', (tester) async {
    await pumpPage(tester);
    expect(find.text('The Long Road'), findsOneWidget);
    expect(find.text('Midnight Pact'), findsOneWidget);
    expect(find.text('A New Dawn'), findsOneWidget);
  });

  testWidgets('Finished filter shows only finished stories', (tester) async {
    await pumpPage(tester);
    // The tile badges say 'Finished' too — tap the filter chip.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Finished'));
    await env.settle(tester, animating: true);
    expect(find.text('The Long Road'), findsOneWidget);
    expect(find.text('Midnight Pact'), findsNothing);
    expect(find.text('A New Dawn'), findsNothing);
  });

  testWidgets('NSFW filter shows only NSFW stories', (tester) async {
    await pumpPage(tester);
    // The tile badge says 'NSFW' too — tap the filter chip.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'NSFW'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'NSFW'));
    await env.settle(tester, animating: true);
    expect(find.text('Midnight Pact'), findsOneWidget);
    expect(find.text('The Long Road'), findsNothing);
    expect(find.text('A New Dawn'), findsNothing);
  });

  testWidgets('NSFW stories hide while the NSFW filter is on', (tester) async {
    env.settings.hideNsfwPublished.value = true;
    try {
      await pumpPage(tester);
      expect(find.text('The Long Road'), findsOneWidget);
      expect(find.text('A New Dawn'), findsOneWidget);
      expect(find.text('Midnight Pact'), findsNothing);
    } finally {
      env.settings.hideNsfwPublished.value = false;
    }
  });

  testWidgets('story detail shows chapters in order and the cast', (
    tester,
  ) async {
    await pumpPage(tester);
    // The Long Road is the last tile and sits just below the
    // fold: drag the list up to bring it on screen before
    // tapping it (ensureVisible leaves it where it is here).
    await tester.drag(find.byType(ListView).first, const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('The Long Road'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    // Chapters in reading order: One above Two.
    final Offset one = tester.getTopLeft(find.text('Chapter One'));
    final Offset two = tester.getTopLeft(find.text('Chapter Two'));
    expect(one.dy, lessThan(two.dy));
    expect(find.text('It began.'), findsOneWidget);
    // The cast sits below the fold: scroll it into view first.
    await tester.scrollUntilVisible(find.text('Lena Local'), 300);
    expect(find.text('Lena Local'), findsOneWidget);
    expect(find.text('Faye F-List'), findsOneWidget);
  });

  testWidgets('story detail opens the chapter reader, then editor', (
    tester,
  ) async {
    await pumpPage(tester);
    // The Long Road is the last tile and sits just below the
    // fold: drag the list up to bring it on screen before
    // tapping it (ensureVisible leaves it where it is here).
    await tester.drag(find.byType(ListView).first, const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('The Long Road'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Chapter One'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    // Tapping a chapter opens the reader; editing is explicit.
    expect(find.text('Chapter 1 of 2'), findsOneWidget);
    expect(find.text('It began.'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit chapter'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Chapter 1: Chapter One'), findsOneWidget);
  });
}
