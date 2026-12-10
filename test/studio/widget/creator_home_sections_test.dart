import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The creator Home feed sections: per-kind "Recent <kind>"
/// grids (manual entries, newest first, empty kinds hidden),
/// the Urgent and Due-this-week work sections, and the NSFW
/// portfolio switch hiding NSFW manual entries.
///
/// The manual tiles here are URL entries with no thumbnail, so
/// they render the placeholder and never touch the network.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = StudioRepository(database: env.sqlite);

    final DateTime today = DateTime.now();
    final DateTime monday = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(Duration(days: today.weekday - 1));
    final DateTime outOfWeek = monday.add(const Duration(days: 10));

    await repository.insertWork(
      StudioWork(
        title: 'Urgent work',
        urgency: StudioWorkUrgency.high,
        dueDate: outOfWeek,
      ),
    );
    // Overdue at any weekday: 10 days ago is always before this
    // week's Monday, so it is urgent but never "due this week".
    await repository.insertWork(
      StudioWork(
        title: 'Overdue work',
        urgency: StudioWorkUrgency.low,
        dueDate: today.subtract(const Duration(days: 10)),
      ),
    );
    // Sunday of this week: always in-week and never past, so it
    // is due-this-week but never overdue.
    await repository.insertWork(
      StudioWork(
        title: 'Due soon work',
        status: StudioWorkStatus.inProgress,
        dueDate: monday.add(const Duration(days: 6)),
      ),
    );
    await repository.insertWork(
      StudioWork(
        title: 'Done work',
        urgency: StudioWorkUrgency.high,
        status: StudioWorkStatus.done,
        dueDate: monday.add(const Duration(days: 6)),
      ),
    );
    await repository.insertWork(
      StudioWork(
        title: 'Low work',
        urgency: StudioWorkUrgency.low,
        dueDate: monday.add(const Duration(days: 6)),
      ),
    );

    final int newerId = await repository.insertManualPublished(
      ManualPublishedWork(
        host: 'derpibooru.org',
        postId: 1,
        kind: PublishedWorkKind.commission,
        title: 'Newer commission',
        url: 'https://derpibooru.org/images/1',
      ),
    );
    final int olderId = await repository.insertManualPublished(
      ManualPublishedWork(
        host: 'derpibooru.org',
        postId: 2,
        kind: PublishedWorkKind.commission,
        title: 'Older commission',
        url: 'https://derpibooru.org/images/2',
      ),
    );
    await repository.insertManualPublished(
      ManualPublishedWork(
        host: 'e621.net',
        postId: 3,
        title: 'Only artwork',
        url: 'https://e621.net/posts/3',
      ),
    );
    await repository.insertManualPublished(
      ManualPublishedWork(
        host: 'e621.net',
        postId: 4,
        kind: PublishedWorkKind.commission,
        title: 'Hidden NSFW commission',
        nsfw: true,
        url: 'https://e621.net/posts/4',
      ),
    );
    // Pin the order: the "newer" entry keeps its insert time,
    // the "older" one is moved two days back.
    final ManualPublishedWork? older = await repository.getManualPublished(
      olderId,
    );
    await repository.updateManualPublished(
      older!.copyWith(
        createdAt: DateTime.now().subtract(const Duration(days: 2)),
      ),
    );
    final ManualPublishedWork? newer = await repository.getManualPublished(
      newerId,
    );
    expect(newer, isNotNull);
  });

  tearDownAll(() async {
    await env.dispose();
  });

  Future<void> pumpHome(WidgetTester tester) async {
    // A tall viewport: the Home is a lazily-built ListView, so
    // the sections below the fold (the recent grids, the activity
    // log) are only built when they are on screen.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CreatorHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
  }

  testWidgets('recent grids show newest first and hide empty kinds', (
    tester,
  ) async {
    await pumpHome(tester);

    expect(find.text('Recent Commissions'), findsOneWidget);
    expect(find.text('Newer commission'), findsOneWidget);
    expect(find.text('Older commission'), findsOneWidget);
    expect(find.text('Hidden NSFW commission'), findsOneWidget);
    expect(find.text('Recent Artworks'), findsOneWidget);
    expect(find.text('Only artwork'), findsOneWidget);
    // No manual entries of these kinds: no section at all.
    expect(find.text('Recent Art Trades'), findsNothing);
    expect(find.text('Recent Fan Arts'), findsNothing);
    expect(find.text('Recent YCH'), findsNothing);

    // The grid lays tiles out in rows, so "newest first" is
    // reading order: an earlier (row, column) position.
    final Offset newerTopLeft = tester.getTopLeft(
      find.text('Newer commission'),
    );
    final Offset olderTopLeft = tester.getTopLeft(
      find.text('Older commission'),
    );
    final bool newerFirst =
        newerTopLeft.dy < olderTopLeft.dy ||
        (newerTopLeft.dy == olderTopLeft.dy &&
            newerTopLeft.dx < olderTopLeft.dx);
    expect(newerFirst, isTrue);
  });

  testWidgets('urgent and due-this-week list only the open works', (
    tester,
  ) async {
    await pumpHome(tester);

    expect(find.text('Urgent'), findsOneWidget);
    expect(find.text('Urgent work'), findsOneWidget);
    // Overdue is urgent even at low urgency, with the badge —
    // and it is not "due this week" (due 10 days ago).
    expect(find.text('Overdue work'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Due this week'), findsOneWidget);
    expect(find.text('Due soon work'), findsOneWidget);
    // Low urgency keeps a work out of Urgent, but not out of
    // Due this week — that section only needs it open and due.
    expect(find.text('Low work'), findsOneWidget);
    // Done (not open) is in neither section.
    expect(find.text('Done work'), findsNothing);
    // The activity log is still below the new sections.
    expect(find.text('Recent activity'), findsOneWidget);
  });

  testWidgets('tapping an urgent work opens its detail page', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.text('Urgent work'));
    await env.settle(tester);
    expect(find.text('Status'), findsOneWidget);
  });

  testWidgets('plus button lists Creator categories and opens add flow', (
    tester,
  ) async {
    await pumpHome(tester);

    await tester.tap(find.byTooltip('Add to Creator'));
    await env.settle(tester);
    expect(find.text('Add to Creator'), findsOneWidget);
    for (final String label in [
      'Commissions',
      'Artworks',
      'Art Trades',
      'Fan Arts',
      'YCH',
      'Requests',
      'Projects',
      'Comics',
      'References',
      'Journal / Notes',
      'Materials',
      'Custom Templates',
      'Tasks',
      'Create new category…',
    ]) {
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: label,
      );
    }

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('References'),
      ),
    );
    await env.settle(tester);
    expect(find.text('New reference'), findsOneWidget);
  });

  testWidgets('plus button can create a new Creator category', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.byTooltip('Add to Creator'));
    await env.settle(tester);
    await tester.tap(find.text('Create new category…'));
    await env.settle(tester);
    expect(find.text('New Creator category'), findsOneWidget);
    expect(find.text('Import icon'), findsOneWidget);
  });

  testWidgets('NSFW manual entries hide when the portfolio switch is on', (
    tester,
  ) async {
    addTearDown(() {
      env.settings.hideNsfwPublished.value = false;
    });
    env.settings.hideNsfwPublished.value = true;
    await pumpHome(tester);

    expect(find.text('Hidden NSFW commission'), findsNothing);
    expect(find.text('Newer commission'), findsOneWidget);
    expect(find.text('Recent Commissions'), findsOneWidget);
  });
}
