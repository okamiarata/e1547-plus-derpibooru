import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Widget smoke tests for the feeds-mode pages: the empty states
/// (no subscriptions, no useful pages) render with their Add
/// buttons. Fetching, dialogs and the wiki tabs are covered by
/// the data-layer tests and still need a real device (see
/// FEEDS.md, "What Okami must test").
void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() => env.dispose());

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

  testWidgets('FeedsPage shows the no-feeds empty state', (tester) async {
    await tester.pumpWidget(wrap(const FeedsPage()));
    await tester.pumpAndSettle();
    expect(find.text('No feeds yet'), findsOneWidget);
    expect(find.text('Add a feed'), findsOneWidget);
  });

  testWidgets('FeedsPage home variant hides the manage button', (tester) async {
    await tester.pumpWidget(wrap(const FeedsPage(manage: false)));
    await tester.pumpAndSettle();
    expect(find.text('No feeds yet'), findsOneWidget);
    expect(find.byTooltip('Manage feeds'), findsNothing);
    expect(find.byTooltip('Refresh feeds'), findsOneWidget);
  });

  testWidgets('UsefulPagesPage shows the empty state with an Add button', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const UsefulPagesPage()));
    await tester.pumpAndSettle();
    expect(find.text('No useful pages yet'), findsOneWidget);
    expect(find.text('Add a page'), findsOneWidget);
  });

  testWidgets('FeedsSearchPage shows both tabs and the query field', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const FeedsSearchPage()));
    await tester.pumpAndSettle();
    expect(find.text('Feed items'), findsOneWidget);
    expect(find.text('Wikis'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
}
