import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Widget tests for the saved feed sections (round 25): the
/// Favorites page (with its Watch Later filter) and the History
/// page render their feed_marks as Cards, and a favorited
/// journal renders with its journal card.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository studio;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    studio = StudioRepository(database: env.sqlite);
  });

  tearDownAll(() => env.dispose());

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

  /// Waits until [isSettled] is true (or the rounds run out):
  /// `env.settle` only tracks HTTP `_inFlight`, not real file
  /// I/O — a feed-mark read is a Drift read, so a test waiting
  /// on one must pump until the finder shows it.
  Future<void> pumpUntil(
    WidgetTester tester,
    FutureOr<bool> Function() isSettled,
  ) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (await isSettled()) break;
      }
    });
    await tester.pump();
  }

  Future<void> resetMarks() async {
    for (final FeedMark mark in await studio.listFavoriteFeedMarks()) {
      await studio.clearFeedMark(mark.key);
    }
    for (final FeedMark mark in await studio.listWatchLaterFeedMarks()) {
      await studio.clearFeedMark(mark.key);
    }
    for (final FeedMark mark in await studio.listReadFeedMarks()) {
      await studio.clearFeedMark(mark.key);
    }
    for (final StudioNote note in await studio.allNotes()) {
      await studio.deleteNote(note.id!);
    }
  }

  Future<void> seedFavorite() async {
    await studio.setFeedMarkFields(
      'https://example.com/a',
      favorite: true,
      title: 'Saved article',
      feedTitle: 'News feed',
      imageUrl: 'https://example.com/a.jpg',
    );
  }

  testWidgets('Favorites shows favorited feed items as cards', (tester) async {
    await resetMarks();
    await seedFavorite();

    await tester.pumpWidget(wrap(const FeedFavoritesPage()));
    await pumpUntil(
      tester,
      () => find.text('Saved article').evaluate().isNotEmpty,
    );

    expect(find.text('Saved article'), findsOneWidget);
    expect(find.byType(FeedItemCard), findsOneWidget);
    expect(find.text('No favorites yet'), findsNothing);
  });

  testWidgets('Favorites is empty without favorites', (tester) async {
    await resetMarks();

    await tester.pumpWidget(wrap(const FeedFavoritesPage()));
    await pumpUntil(
      tester,
      () => find.text('No favorites yet').evaluate().isNotEmpty,
    );

    expect(find.text('No favorites yet'), findsOneWidget);
  });

  testWidgets('the Watch Later filter shows watch-later items', (tester) async {
    await resetMarks();
    await seedFavorite();
    await studio.setFeedMarkFields(
      'https://example.com/b',
      watchLater: true,
      title: 'Later article',
      feedTitle: 'News feed',
    );

    await tester.pumpWidget(wrap(const FeedFavoritesPage()));
    await pumpUntil(
      tester,
      () => find.text('Saved article').evaluate().isNotEmpty,
    );

    // Favorites first: the liked item shows, the watch-later
    // one does not.
    expect(find.text('Saved article'), findsOneWidget);
    expect(find.text('Later article'), findsNothing);

    await tester.tap(find.text('Watch Later'));
    await pumpUntil(
      tester,
      () => find.text('Later article').evaluate().isNotEmpty,
    );
    expect(find.text('Later article'), findsOneWidget);
    expect(find.text('Saved article'), findsNothing);

    // 'Favorites' is both the page title and the filter chip:
    // tap the chip, not the AppBar title.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Favorites'));
    await pumpUntil(
      tester,
      () => find.text('Saved article').evaluate().isNotEmpty,
    );
    expect(find.text('Saved article'), findsOneWidget);
    expect(find.text('Later article'), findsNothing);
  });

  testWidgets('History shows read items as cards', (tester) async {
    await resetMarks();
    await studio.setFeedMarkFields(
      'https://example.com/a',
      read: true,
      title: 'Read article',
      feedTitle: 'News feed',
    );

    await tester.pumpWidget(wrap(const FeedHistoryPage()));
    await pumpUntil(
      tester,
      () => find.text('Read article').evaluate().isNotEmpty,
    );

    expect(find.text('Read article'), findsOneWidget);
    expect(find.byType(FeedItemCard), findsOneWidget);
  });

  testWidgets('History is empty without read items', (tester) async {
    await resetMarks();

    await tester.pumpWidget(wrap(const FeedHistoryPage()));
    await pumpUntil(
      tester,
      () => find.text('Nothing read yet').evaluate().isNotEmpty,
    );

    expect(find.text('Nothing read yet'), findsOneWidget);
  });

  testWidgets('a favorited journal renders with its journal card', (
    tester,
  ) async {
    await resetMarks();
    final int noteId = await studio.insertNote(
      StudioNote(
        title: 'A journal entry',
        subtitle: 'A subtitle',
        body: 'Some journal text.',
        type: StudioNoteType.journal,
      ),
    );
    await studio.setFeedMarkFields(
      'journal:$noteId',
      favorite: true,
      title: 'A journal entry',
      feedTitle: 'Journal',
    );

    await tester.pumpWidget(wrap(const FeedFavoritesPage()));
    await pumpUntil(
      tester,
      () => find.byType(JournalEntryCard).evaluate().isNotEmpty,
    );

    expect(find.byType(JournalEntryCard), findsOneWidget);
    expect(find.text('A journal entry'), findsWidgets);
  });

  testWidgets('un-liking from Favorites removes the row', (tester) async {
    await resetMarks();
    await seedFavorite();

    await tester.pumpWidget(wrap(const FeedFavoritesPage()));
    await pumpUntil(
      tester,
      () => find.text('Saved article').evaluate().isNotEmpty,
    );

    await tester.tap(find.byTooltip('Remove from favorites'));
    await pumpUntil(
      tester,
      () => find.text('No favorites yet').evaluate().isNotEmpty,
    );

    expect(find.text('Saved article'), findsNothing);
    expect(find.text('No favorites yet'), findsOneWidget);
    expect(await studio.getFeedMark('https://example.com/a'), isNull);
  });
}
