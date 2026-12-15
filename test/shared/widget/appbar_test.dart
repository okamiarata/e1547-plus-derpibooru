import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  testWidgets(
    'a skeleton page handles its back button and blocks its actions',
    (tester) async {
      int backs = 0;
      int actions = 0;
      // DefaultAppBar reads Settings.drawerMode (round 24: the
      // IdentitySwitcher is hidden outside viewer mode).
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.getInstance();
      await tester.pumpWidget(
        MaterialApp(
          home: Provider<Settings>.value(
            value: settings,
            child: Skeletonizer(
              ignorePointers: false,
              child: Scaffold(
                appBar: DefaultAppBar(
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => backs++,
                  ),
                  title: const Text('title'),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.info_outline),
                      onPressed: () => actions++,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.tap(find.byIcon(Icons.info_outline), warnIfMissed: false);
      await tester.pump(const Duration(seconds: 1));

      expect(backs, 1);
      expect(actions, 0);
    },
  );

  testWidgets(
    '§371 collapsed rail hides the app bar hamburger, expanded restores it',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.getInstance();
      drawerCollapsedSwitch.value = true;
      addTearDown(() => drawerCollapsedSwitch.value = false);
      await tester.pumpWidget(
        Provider<Settings>.value(
          value: settings,
          child: MaterialApp(
            routes: {
              '/': (context) => Scaffold(
                drawer: const Drawer(child: Text('menu')),
                appBar: const DefaultAppBar(
                  title: Text('Home'),
                  showIdentitySwitcher: false,
                ),
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).pushNamed('/next'),
                    child: const Text('open next'),
                  ),
                ),
              ),
              '/next': (context) => const Scaffold(
                drawer: Drawer(child: Text('menu')),
                appBar: DefaultAppBar(
                  title: Text('Next'),
                  showIdentitySwitcher: false,
                ),
                body: Text('next page'),
              ),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Root: only the rail hamburger exists in the real app;
      // the app bar adds none.
      expect(find.byIcon(Icons.menu), findsNothing);

      await tester.tap(find.text('open next'));
      await tester.pumpAndSettle();
      // Pushed page: back only, still no duplicate hamburger.
      expect(find.byIcon(Icons.menu), findsNothing);
      expect(find.byType(BackButton), findsOneWidget);

      // Expanded mode is unchanged: menu returns beside back.
      drawerCollapsedSwitch.value = false;
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.menu), findsOneWidget);
    },
  );

  testWidgets('§371 collapsed rail hides the sliver app bar hamburger', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.getInstance();
    drawerCollapsedSwitch.value = true;
    addTearDown(() => drawerCollapsedSwitch.value = false);
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: settings,
        child: MaterialApp(
          home: Scaffold(
            drawer: const Drawer(child: Text('menu')),
            body: NestedScrollView(
              headerSliverBuilder: (context, innerBoxIsScrolled) => [
                const DefaultSliverAppBar(
                  title: Text('Home'),
                  showIdentitySwitcher: false,
                ),
              ],
              body: const Text('body'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.menu), findsNothing);
    drawerCollapsedSwitch.value = false;
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.menu), findsOneWidget);
  });
}
