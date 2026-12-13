import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/widget/drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Settings> settingsWith(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    return Settings(await SharedPreferences.getInstance());
  }

  group('task 13 mode settings', () {
    test('all modes enabled by default, in enum order', () async {
      final Settings settings = await settingsWith({});
      expect(settings.orderedDrawerModes, DrawerMode.values);
      expect(settings.enabledDrawerModes, DrawerMode.values);
      expect(settings.drawerMode.value, DrawerMode.viewer);
    });

    test('saved order and disabled set are restored', () async {
      final Settings settings = await settingsWith({
        'drawerModeOrder': ['feeds', 'viewer', 'creator', 'characters'],
        'disabledDrawerModes': ['creator'],
        'drawerMode': 'feeds',
      });
      expect(settings.orderedDrawerModes, [
        DrawerMode.feeds,
        DrawerMode.viewer,
        DrawerMode.creator,
        DrawerMode.characters,
      ]);
      expect(settings.enabledDrawerModes, [
        DrawerMode.feeds,
        DrawerMode.viewer,
        DrawerMode.characters,
      ]);
      expect(settings.drawerMode.value, DrawerMode.feeds);
    });

    test('unknown names ignored, missing modes appended', () async {
      final Settings settings = await settingsWith({
        'drawerModeOrder': ['bogus', 'characters', 'characters'],
        'disabledDrawerModes': ['bogus'],
      });
      expect(settings.orderedDrawerModes, [
        DrawerMode.characters,
        DrawerMode.viewer,
        DrawerMode.creator,
        DrawerMode.feeds,
      ]);
      expect(settings.enabledDrawerModes, settings.orderedDrawerModes);
    });

    test('disabling the current mode falls back to first enabled '
        'in user order, and persists', () async {
      final Settings settings = await settingsWith({
        'drawerModeOrder': ['creator', 'feeds', 'viewer', 'characters'],
        'drawerMode': 'creator',
      });
      expect(settings.setDrawerModeEnabled(DrawerMode.creator, false), isTrue);
      expect(settings.drawerMode.value, DrawerMode.feeds);
      expect(settings.enabledDrawerModes, [
        DrawerMode.feeds,
        DrawerMode.viewer,
        DrawerMode.characters,
      ]);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('disabledDrawerModes'), ['creator']);
      expect(prefs.getString('drawerMode'), 'feeds');
      // Re-enabling does not steal the current mode back.
      expect(settings.setDrawerModeEnabled(DrawerMode.creator, true), isTrue);
      expect(settings.drawerMode.value, DrawerMode.feeds);
      expect(settings.enabledDrawerModes.first, DrawerMode.creator);
    });

    test('the last enabled mode cannot be disabled', () async {
      final Settings settings = await settingsWith({});
      for (final DrawerMode mode in [
        DrawerMode.creator,
        DrawerMode.characters,
        DrawerMode.feeds,
      ]) {
        expect(settings.setDrawerModeEnabled(mode, false), isTrue);
      }
      expect(settings.enabledDrawerModes, [DrawerMode.viewer]);
      expect(settings.setDrawerModeEnabled(DrawerMode.viewer, false), isFalse);
      expect(settings.enabledDrawerModes, [DrawerMode.viewer]);
      expect(settings.drawerMode.value, DrawerMode.viewer);
    });

    test('a saved current mode that is disabled falls back on load', () async {
      final Settings settings = await settingsWith({
        'drawerMode': 'creator',
        'disabledDrawerModes': ['creator', 'viewer'],
      });
      expect(settings.drawerMode.value, DrawerMode.characters);
    });

    test('a saved set with every mode off turns them all back on', () async {
      final Settings settings = await settingsWith({
        'drawerMode': 'feeds',
        'disabledDrawerModes': DrawerMode.values.map((m) => m.name).toList(),
      });
      expect(settings.enabledDrawerModes, DrawerMode.values);
      expect(settings.drawerMode.value, DrawerMode.feeds);
    });

    test('reorder persists the full order', () async {
      final Settings settings = await settingsWith({});
      // onReorderItem semantics: newIndex already adjusted.
      settings.reorderDrawerModes(3, 0);
      expect(settings.orderedDrawerModes, [
        DrawerMode.feeds,
        DrawerMode.viewer,
        DrawerMode.creator,
        DrawerMode.characters,
      ]);
      settings.reorderDrawerModes(0, 2);
      expect(settings.orderedDrawerModes, [
        DrawerMode.viewer,
        DrawerMode.creator,
        DrawerMode.feeds,
        DrawerMode.characters,
      ]);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('drawerModeOrder'), [
        'viewer',
        'creator',
        'feeds',
        'characters',
      ]);
    });
  });

  group('task 13 drawer switcher', () {
    Future<Settings> showSwitcher(
      WidgetTester tester,
      Map<String, Object> values,
    ) async {
      final Settings settings = await settingsWith(values);
      final RouterDrawerController controller = RouterDrawerController(
        destinations: const [],
      );
      await tester.pumpWidget(
        Provider<Settings>.value(
          value: settings,
          child: ChangeNotifierProvider<RouterDrawerController>.value(
            value: controller,
            child: MaterialApp(
              theme: ThemeData(
                colorScheme: const ColorScheme.light(
                  primary: Color(0xFF123456),
                ),
              ),
              home: const Scaffold(body: DrawerModeSwitcher()),
            ),
          ),
        ),
      );
      await tester.pump();
      return settings;
    }

    testWidgets('shows only enabled modes, in user order, with the '
        'current name in accent above the icons', (tester) async {
      await showSwitcher(tester, {
        'drawerModeOrder': ['feeds', 'characters', 'viewer', 'creator'],
        'disabledDrawerModes': ['characters'],
        'drawerMode': 'feeds',
      });
      expect(find.byTooltip('Characters'), findsNothing);
      final double feedsX = tester.getCenter(find.byTooltip('Feeds')).dx;
      final double viewerX = tester.getCenter(find.byTooltip('Viewer')).dx;
      final double creatorX = tester.getCenter(find.byTooltip('Creator')).dx;
      expect(feedsX < viewerX && viewerX < creatorX, isTrue);
      final Text name = tester.widget(find.text('Feeds'));
      expect(name.style?.color, const Color(0xFF123456));
      expect(
        tester.getCenter(find.text('Feeds')).dy <
            tester.getCenter(find.byTooltip('Feeds')).dy,
        isTrue,
      );
    });

    testWidgets('disabling the current mode live falls back in the '
        'switcher', (tester) async {
      final Settings settings = await showSwitcher(tester, {
        'drawerMode': 'creator',
      });
      expect(find.text('Creator'), findsOneWidget);
      settings.setDrawerModeEnabled(DrawerMode.creator, false);
      await tester.pump();
      expect(settings.drawerMode.value, DrawerMode.viewer);
      expect(find.byTooltip('Creator'), findsNothing);
      expect(find.text('Viewer'), findsOneWidget);
    });
  });

  group('task 13 settings section', () {
    Future<Settings> showSection(
      WidgetTester tester,
      Map<String, Object> values,
    ) async {
      final Settings settings = await settingsWith(values);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DrawerModesSettings(settings: settings),
            ),
          ),
        ),
      );
      await tester.pump();
      return settings;
    }

    Finder switchIn(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(ListTile)),
      matching: find.byType(Switch),
    );

    testWidgets('rows have drag handles and switches; global viewers '
        'locked on', (tester) async {
      await showSection(tester, {});
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(4));
      for (final DrawerMode mode in DrawerMode.values) {
        expect(find.text(mode.label), findsOneWidget);
        final Switch toggle = tester.widget(switchIn(mode.label));
        expect(toggle.value, isTrue);
        expect(toggle.onChanged, isNotNull);
      }
      expect(find.text('Global viewers'), findsOneWidget);
      final Switch viewers = tester.widget(switchIn('Global viewers'));
      expect(viewers.value, isTrue);
      expect(viewers.onChanged, isNull);
    });

    testWidgets('turning the current mode off falls back; the last '
        'enabled switch locks', (tester) async {
      final Settings settings = await showSection(tester, {
        'drawerMode': 'creator',
      });
      await tester.tap(switchIn('Creator'));
      await tester.pump();
      expect(settings.isDrawerModeEnabled(DrawerMode.creator), isFalse);
      expect(settings.drawerMode.value, DrawerMode.viewer);
      expect(find.text('Hidden from the drawer'), findsOneWidget);

      await tester.tap(switchIn('Characters'));
      await tester.pump();
      await tester.tap(switchIn('Feeds'));
      await tester.pump();
      expect(settings.enabledDrawerModes, [DrawerMode.viewer]);
      final Switch viewer = tester.widget(switchIn('Viewer'));
      expect(viewer.value, isTrue);
      expect(viewer.onChanged, isNull);
      expect(find.text('At least one mode must stay enabled'), findsOneWidget);
    });

    testWidgets('reorder callback moves the row and persists', (tester) async {
      final Settings settings = await showSection(tester, {});
      final ReorderableListView list = tester.widget(
        find.byType(ReorderableListView),
      );
      list.onReorderItem!(3, 0);
      await tester.pump();
      expect(settings.orderedDrawerModes.first, DrawerMode.feeds);
      final double feedsY = tester.getCenter(find.text('Feeds')).dy;
      final double viewerY = tester.getCenter(find.text('Viewer')).dy;
      expect(feedsY < viewerY, isTrue);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('drawerModeOrder')?.first, 'feeds');
    });
  });
}
