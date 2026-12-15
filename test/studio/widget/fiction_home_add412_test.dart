import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §412: Fiction Home's + selector, like Creator Home's,
/// opens the chosen section WITH its add/create menu (or
/// editor) already open — not just the section. Character
/// used to jump straight into the character editor, and the
/// other sections were pushed without their `autoAdd` flag.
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

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  /// Pump Fiction Home, tap its +, then tap [choice] in the
  /// Add-to-Fiction menu (§413 unified).
  Future<void> chooseFromFictionAdd(WidgetTester tester, String choice) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CharactersHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);

    await tester.tap(find.byTooltip('Add to Fiction'));
    await env.settle(tester, animating: true);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(choice),
      ),
      findsOneWidget,
      reason: 'Add-to-Fiction menu (§413 unified) should offer $choice',
    );

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(choice),
      ),
    );
    await env.settle(tester, animating: true);
  }

  Finder dialogText(Type dialog, String text) =>
      find.descendant(of: find.byType(dialog), matching: find.text(text));

  testWidgets('Character opens Characters with add menu open', (tester) async {
    await chooseFromFictionAdd(tester, 'Character');

    expect(find.byType(CharactersPage), findsOneWidget);
    expect(
      tester.widget<CharactersPage>(find.byType(CharactersPage)).autoAdd,
      isTrue,
    );
    // The section's own add menu is already open…
    expect(dialogText(SimpleDialog, 'Add character'), findsOneWidget);
    expect(dialogText(SimpleDialog, 'Create character'), findsOneWidget);
    expect(
      dialogText(SimpleDialog, 'Import from Characters sources'),
      findsOneWidget,
    );
    // …instead of jumping straight into the editor.
    expect(find.byType(CharacterEditorPage), findsNothing);
  });

  testWidgets('Story / Fanfic opens Stories with add menu open', (
    tester,
  ) async {
    await chooseFromFictionAdd(tester, 'Story / Fanfic');

    expect(find.byType(StoriesPage), findsOneWidget);
    expect(
      tester.widget<StoriesPage>(find.byType(StoriesPage)).autoAdd,
      isTrue,
    );
    expect(dialogText(SimpleDialog, 'Add to Stories'), findsOneWidget);
    expect(dialogText(SimpleDialog, 'Write a story'), findsOneWidget);
  });

  testWidgets('Comic opens Fiction Comics with new-comic dialog open', (
    tester,
  ) async {
    await chooseFromFictionAdd(tester, 'Comic');

    expect(find.byType(CreatorComicsPage), findsOneWidget);
    final CreatorComicsPage page = tester.widget<CreatorComicsPage>(
      find.byType(CreatorComicsPage),
    );
    expect(page.scope, 'fiction');
    expect(page.autoAdd, isTrue);
    expect(dialogText(AlertDialog, 'New comic'), findsOneWidget);
  });

  testWidgets('Lore / Wiki opens Lore with add menu open', (tester) async {
    await chooseFromFictionAdd(tester, 'Lore / Wiki');

    expect(find.byType(LoreWikiPage), findsOneWidget);
    expect(
      tester.widget<LoreWikiPage>(find.byType(LoreWikiPage)).autoAdd,
      isTrue,
    );
    expect(dialogText(SimpleDialog, 'Add lore entry'), findsOneWidget);
    expect(dialogText(SimpleDialog, 'Write an entry'), findsOneWidget);
  });

  testWidgets('Mission / Quest opens Missions with editor open', (
    tester,
  ) async {
    await chooseFromFictionAdd(tester, 'Mission / Quest');

    // The editor route covers the Missions section, so the
    // section page itself is offstage underneath it.
    final Finder missionsPage = find.byType(
      StudioTasksPage,
      skipOffstage: false,
    );
    expect(missionsPage, findsOneWidget);
    final StudioTasksPage page = tester.widget<StudioTasksPage>(missionsPage);
    expect(page.scope, StudioTaskScope.missions);
    expect(page.autoAdd, isTrue);
    expect(find.byType(StudioTaskEditorPage), findsOneWidget);
    expect(find.text('New mission / quest'), findsOneWidget);
  });
}
