import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/data/navigation.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/share_link.dart';
import 'package:e1547/user/widget/drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

Future<Settings> _settings([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return Settings(await SharedPreferences.getInstance());
}

RouterDrawerController _controller() => RouterDrawerController(
  destinations: [
    NamedRouterDrawerDestination(
      path: '/',
      name: 'Home',
      icon: const Icon(Icons.home),
      unique: true,
      builder: (context) => const _HomePage(),
    ),
    NamedRouterDrawerDestination(
      path: '/section',
      name: 'Section',
      icon: const Icon(Icons.star),
      builder: (context) => const _SectionPage(),
    ),
  ],
);

Widget _app(Settings settings, RouterDrawerController controller) =>
    Provider<Settings>.value(
      value: settings,
      child: ChangeNotifierProvider<RouterDrawerController>.value(
        value: controller,
        child: MaterialApp(routes: controller.routes),
      ),
    );

class _HomePage extends StatelessWidget {
  const _HomePage();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const DefaultAppBar(title: Text('Home page')),
    drawer: const Drawer(child: DrawerModeSwitcher()),
    body: ValueListenableBuilder<DrawerMode>(
      valueListenable: context.read<Settings>().drawerMode,
      builder: (context, mode, child) => Text('Home of ${mode.label}'),
    ),
  );
}

class _SectionPage extends StatelessWidget {
  const _SectionPage();

  @override
  Widget build(BuildContext context) => const Scaffold(
    appBar: DefaultAppBar(title: Text('Section page')),
    drawer: Drawer(child: DrawerModeSwitcher()),
    body: Text('where I was'),
  );
}

void main() {
  group('task 8 How to use?', () {
    test('drawer destination: help icon, every mode, pushed', () {
      final NamedRouterDrawerDestination destination = rootDestintations
          .whereType<NamedRouterDrawerDestination>()
          .singleWhere((d) => d.path == '/how-to-use');
      expect(destination.name, 'How to use?');
      expect(destination.icon, isA<Icon>());
      expect((destination.icon! as Icon).icon, Icons.help_outline);
      // No visible callback: it shows in every mode.
      expect(destination.visible, isNull);
      // Pushed, not reset: back returns to where the user was.
      expect(destination.unique, isFalse);
      // §264: Settings, About and How to use? at the bottom.
      final List<String> paths = rootDestintations.map((d) => d.path).toList();
      expect(paths.sublist(paths.length - 3), [
        '/settings',
        '/about',
        '/how-to-use',
      ]);
    });

    test('guide covers every mode plus hosts, links and Dev Tools', () {
      final List<String> titles = howToUseSections
          .map((s) => s.titleEn)
          .toList();
      for (final DrawerMode mode in DrawerMode.values) {
        expect(titles, contains(mode.label));
        expect(
          howToUseSections.where((s) => howToUseModeFor(s) == mode).length,
          1,
        );
      }
      expect(titles, contains('Modes and navigation'));
      expect(titles, contains('Custom Hosts (limited compatibility)'));
      expect(titles, contains('Shared links'));
      expect(titles, contains('Dev Tools'));
      // §266: full requirements moved here from Dev Tools.
      for (final String title in [
        'Requirements every Custom Host obeys',
        'Gallery adapter',
        'Make your pages importable by link',
        'Feeds source',
        'Experiment with the app',
        'Fiction source',
        'Creator source',
      ]) {
        expect(titles, contains(title));
      }
      // Honest limits, in the text itself.
      final String all = howToUseSections.expand((s) => s.bulletsEn).join('\n');
      expect(all, contains('Enable custom hosts'));
      expect(all, contains('not presets'));
      expect(all, contains('guest read-only'));
      expect(all, contains('Abrir post'));
      expect(all, contains('invalid-link notice'));
      expect(all, contains('Settings > Dev Tools'));
      expect(all, contains('Registry entry'));
      expect(all, contains('Session proof'));
      expect(all, contains('JSON gallery builder'));
      expect(all, contains('?q= and ?filter='));
      expect(all, contains('journal.html'));
      expect(all, isNot(contains('journal2.html')));
      expect(all, contains('journal_entry.html?id='));
      final String allEs = howToUseSections
          .expand((s) => s.bulletsEs)
          .join('\n');
      expect(allEs, contains('Constructor de galería JSON'));
      expect(allEs, contains('Un journal es una feed'));
      expect(all, contains('back arrow returns to where you were'));
    });

    testWidgets('guide page renders its sections and scrolls', (tester) async {
      final Settings settings = await _settings();
      await tester.pumpWidget(
        Provider<Settings>.value(
          value: settings,
          child: ChangeNotifierProvider<RouterDrawerController>.value(
            value: _controller(),
            child: const MaterialApp(home: HowToUsePage()),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('How to use?'), findsOneWidget);
      expect(find.text('Modes and navigation'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Custom Hosts (limited compatibility)'),
        300,
      );
      expect(find.text('Custom Hosts (limited compatibility)'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Dev Tools'), 300);
      expect(find.text('Dev Tools'), findsOneWidget);
    });

    testWidgets('guide follows the interface language (es)', (tester) async {
      final Settings settings = await _settings({'interfaceLanguage': 'es'});
      await tester.pumpWidget(
        Provider<Settings>.value(
          value: settings,
          child: ChangeNotifierProvider<RouterDrawerController>.value(
            value: _controller(),
            child: const MaterialApp(home: HowToUsePage()),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Modos y navegación'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Custom Hosts (compatibilidad limitada)'),
        300,
      );
      expect(
        find.text('Custom Hosts (compatibilidad limitada)'),
        findsOneWidget,
      );
    });

    testWidgets('invalid shared link offers the guide and opens it', (
      tester,
    ) async {
      final Settings settings = await _settings();
      late BuildContext pageContext;
      await tester.pumpWidget(
        Provider<Settings>.value(
          value: settings,
          child: ChangeNotifierProvider<RouterDrawerController>.value(
            value: _controller(),
            child: MaterialApp(
              home: Builder(
                builder: (context) {
                  pageContext = context;
                  return const Scaffold(body: Text('start'));
                },
              ),
            ),
          ),
        ),
      );
      final Future<void> shown = showSharedLinkOptions(
        pageContext,
        url: 'https://example.invalid/not-a-post',
        ensureIdentity: (url) async => true,
      );
      await tester.pumpAndSettle();
      expect(find.text('Enlace no válido'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
      await tester.tap(find.text('How to use?'));
      await tester.pumpAndSettle();
      expect(find.text('Modes and navigation'), findsOneWidget);
      // Back returns to where the user was.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('start'), findsOneWidget);
      await shown;
    });
  });

  group('task 8 mode navigation', () {
    testWidgets('tapping a mode goes to its Home; back returns where I was', (
      tester,
    ) async {
      final Settings settings = await _settings();
      final RouterDrawerController controller = _controller();
      await tester.pumpWidget(_app(settings, controller));
      await tester.pumpAndSettle();
      expect(find.text('Home of Gallery'), findsOneWidget);
      // Root Home: menu only, no back arrow.
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);

      // Go somewhere, then switch mode from the drawer there.
      Navigator.of(
        tester.element(find.text('Home of Gallery')),
      ).pushNamed('/section');
      await tester.pumpAndSettle();
      expect(find.text('where I was'), findsOneWidget);
      // Pushed page: menu and back arrow together.
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      // Task 5/13 intact: current mode name above the icons.
      expect(find.text('Gallery'), findsOneWidget);
      await tester.tap(find.byTooltip('Feeds'));
      await tester.pumpAndSettle();

      expect(settings.drawerMode.value, DrawerMode.feeds);
      expect(find.text('Home of Feeds'), findsOneWidget);
      // The pushed Home shows menu + back.
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('where I was'), findsOneWidget);
    });

    testWidgets('switching mode on a Home replaces it, never stacks', (
      tester,
    ) async {
      final Settings settings = await _settings();
      final RouterDrawerController controller = _controller();
      await tester.pumpWidget(_app(settings, controller));
      await tester.pumpAndSettle();

      for (final String tooltip in ['Creator', 'Fiction', 'Feeds']) {
        await tester.tap(find.byIcon(Icons.menu));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
        expect(find.text('Home of $tooltip'), findsOneWidget);
        // Still the only route: no back arrow, nothing stacked.
        expect(find.byIcon(Icons.arrow_back), findsNothing);
        expect(
          Navigator.of(tester.element(find.text('Home of $tooltip'))).canPop(),
          isFalse,
        );
      }
    });

    testWidgets('disabled modes stay out of the switcher (task 13)', (
      tester,
    ) async {
      final Settings settings = await _settings({
        'disabledDrawerModes': ['characters'],
        'drawerModeOrder': ['feeds', 'viewer', 'creator', 'characters'],
      });
      final RouterDrawerController controller = _controller();
      await tester.pumpWidget(_app(settings, controller));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Fiction'), findsNothing);
      expect(find.byTooltip('Feeds'), findsOneWidget);
      // Order respected: Feeds before Viewer.
      expect(
        tester.getCenter(find.byTooltip('Feeds')).dx <
            tester.getCenter(find.byTooltip('Gallery')).dx,
        isTrue,
      );
      await tester.tap(find.byTooltip('Creator'));
      await tester.pumpAndSettle();
      expect(find.text('Home of Creator'), findsOneWidget);
    });
  });
}
