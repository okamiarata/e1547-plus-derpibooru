import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/new_tab.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §1080 (Okami 2026-12-26 11:47 CST): «al abrir una
/// nueva pestaña, se puede mostrar una ventana tipo
/// navegador con los iconos de los modos, y los de la
/// sección general del menu en formato grid, como en
/// las paginas de new tab de navegador con los
/// enlaces? Y que incluya una barra de busqueda con
/// el boton de fuente y que al buscar nos lleve a
/// buscar a esa fuente de ese modo?»
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Settings> pumpTabs(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    settings.drawerMode.value = DrawerMode.viewer;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        builder: (context, _) => MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            NavigationProvider(
              destinations: [
                NamedRouterDrawerDestination(
                  name: 'Home',
                  path: '/',
                  builder: (_) => const Scaffold(body: Text('tab home')),
                ),
                NamedRouterDrawerDestination(
                  name: 'History',
                  path: '/history',
                  icon: const Icon(Icons.history),
                  group: 'settings',
                  builder: (_) => const Scaffold(body: Text('history page')),
                ),
                NamedRouterDrawerDestination(
                  name: 'Settings',
                  path: '/settings',
                  icon: const Icon(Icons.settings),
                  group: 'settings',
                  builder: (_) => const Scaffold(body: Text('settings page')),
                ),
                NamedRouterDrawerDestination(
                  name: 'New tab',
                  path: newTabRoute,
                  icon: const Icon(Icons.tab_outlined),
                  group: 'new-tab',
                  visible: (_) => false,
                  builder: (_) => const NewTabPage(),
                ),
              ],
            ),
          ],
          child: const WorkspaceTabsLayout(
            child: Scaffold(body: Text('primary app')),
          ),
        ),
        home: const Scaffold(body: Text('app navigator home')),
      ),
    );
    await tester.pumpAndSettle();
    return settings;
  }

  test('§1080 spec round-trips the new tab route', () {
    const WorkspaceTabSpec spec = WorkspaceTabSpec(
      mode: DrawerMode.streaming,
      identityId: 3,
      route: newTabRoute,
    );
    expect(spec.isNewTab, isTrue);
    final WorkspaceTabSpec restored = WorkspaceTabSpec.decodeList(
      WorkspaceTabSpec.encodeList([spec]),
    ).single;
    expect(restored.isNewTab, isTrue);
    expect(restored.mode, DrawerMode.streaming);
  });

  test('§1080 search pages carry the typed query', () {
    expect(const CreatorSearchPage(initialQuery: 'fox').initialQuery, 'fox');
    expect(const CharactersSearchPage(initialQuery: 'fox').initialQuery, 'fox');
    expect(const FeedsSearchPage(initialQuery: 'fox').initialQuery, 'fox');
    expect(
      const PlaylistPage(initialSearchQuery: 'fox').initialSearchQuery,
      'fox',
    );
    const StreamingSectionPage streaming = StreamingSectionPage(
      mode: StreamingBrowseMode.newStreams,
      searchOpen: true,
      initialSearchQuery: 'fox',
      sourceId: 7,
    );
    expect(streaming.initialSearchQuery, 'fox');
    expect(streaming.sourceId, 7);
  });

  testWidgets('§1080 + opens browser-style new tab with grids', (tester) async {
    final Settings settings = await pumpTabs(tester);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    expect(settings.workspaceTabSpecs.single.isNewTab, isTrue);
    expect(settings.activeWorkspaceTab.value, 1);
    // Chip + page title.
    expect(find.text('New tab'), findsWidgets);
    // Search bar: mode picker, source button, field.
    expect(find.byKey(const ValueKey('new-tab-search-mode')), findsOneWidget);
    expect(find.byKey(const ValueKey('new-tab-search-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('new-tab-search-button')), findsOneWidget);
    // Every enabled mode is its own shortcut tile,
    // variants included (Gallery and Manga separate,
    // Multimedia and Streaming separate).
    for (final DrawerMode mode in DrawerMode.values) {
      expect(
        find.byKey(ValueKey('new-tab-mode-${mode.name}')),
        findsOneWidget,
        reason: mode.name,
      );
    }
    // General section grid; the new tab never lists
    // itself there.
    expect(find.text('General'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('new-tab-general-/history')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('new-tab-general-/settings')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('new-tab-general-/new-tab')),
      findsNothing,
    );
    // Muse layout: icon grids LEFT, search + New
    // Submissions/New Comics CENTER, recent feeds
    // RIGHT.
    expect(find.text('New Submissions'), findsOneWidget);
    expect(find.text('New Comics'), findsOneWidget);
    expect(find.text('Recent feeds'), findsOneWidget);
    final double leftDx = tester
        .getTopLeft(find.byKey(const ValueKey('new-tab-left-grids')))
        .dx;
    final double centerDx = tester
        .getTopLeft(find.byKey(const ValueKey('new-tab-center')))
        .dx;
    final double rightDx = tester
        .getTopLeft(find.byKey(const ValueKey('new-tab-right-feeds')))
        .dx;
    expect(centerDx, greaterThan(leftDx + 250));
    expect(rightDx, greaterThan(centerDx + 250));
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1080 general tile opens section and relabels tab', (
    tester,
  ) async {
    final Settings settings = await pumpTabs(tester);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-tab-general-/settings')));
    await tester.pumpAndSettle();
    expect(find.text('settings page'), findsOneWidget);
    expect(settings.workspaceTabSpecs.single.route, '/settings');
    expect(settings.workspaceTabSpecs.single.isNewTab, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1080 mode tile opens that mode home in this tab', (
    tester,
  ) async {
    final Settings settings = await pumpTabs(tester);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-tab-mode-manga')));
    await tester.pumpAndSettle();
    expect(find.text('tab home'), findsOneWidget);
    expect(settings.workspaceTabSpecs.single.mode, DrawerMode.manga);
    expect(settings.workspaceTabSpecs.single.route, '/');
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1080 search mode picker swaps the source button', (
    tester,
  ) async {
    await pumpTabs(tester);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-tab-search-mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Creator').last);
    await tester.pumpAndSettle();
    // Creator search is local: its source button says
    // so instead of naming a Gallery source.
    expect(find.text('Local'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('new-tab-search-field')),
      'fox',
    );
    expect(find.text('fox'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
