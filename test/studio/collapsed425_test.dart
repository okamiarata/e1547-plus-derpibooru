import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/category_segmented.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §425: Gallery detail's stacked +, bookmark and like
/// FABs did not respond in collapsed mode (Okami, phone,
/// on the §402–§417 build). They live in the same
/// end/bottom strip as the §424 Search FAB; this proves
/// the whole stack — nested inner buttons included —
/// activates through the collapsed scale, in both
/// handednesses, plus a plain FAB at every standard
/// location (the app-wide FAB sweep).
void main() {
  late TestEnvironment env;
  late IdentityClient identities;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    identities = IdentityClient(database: env.sqlite);
    final Identity identity = await identities.add(
      const IdentityRequest(host: 'https://e621.net', username: 'okami'),
    );
    await identities.activate(identity.id);
  });

  tearDownAll(() async => env.dispose());

  void collapsed(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
    addTearDown(() {
      drawerExpandedSwitch.value = false;
      drawerCollapsedSwitch.value = false;
    });
  }

  Widget wrap(Widget page, {TextDirection direction = TextDirection.ltr}) {
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    return NavigationProvider(
      destinations: [
        NamedRouterDrawerDestination(
          name: 'Home',
          icon: const Icon(Icons.home),
          path: '/',
          builder: (_) => page,
        ),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        home: page,
        builder: (context, child) => Directionality(
          textDirection: direction,
          child: RouterDrawerMenuLayout(
            navigatorKey: navigatorKey,
            child: child!,
          ),
        ),
      ),
    );
  }

  // The exact detail stack shape: small + FAB, small
  // bookmark FAB wrapping an IconButton, large like FAB
  // wrapping an inner tap target, end-aligned column.
  Widget detailStack(Map<String, int> taps) => Scaffold(
    body: const Center(child: Text('detail')),
    floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
    floatingActionButton: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FloatingActionButton.small(
          key: const Key('plus'),
          heroTag: null,
          onPressed: () => taps['plus'] = taps['plus']! + 1,
          child: const Icon(Icons.add),
        ),
        const SizedBox(height: 12),
        FloatingActionButton.small(
          heroTag: null,
          onPressed: () {},
          child: IconButton(
            key: const Key('bookmark'),
            icon: const Icon(Icons.bookmark_border),
            onPressed: () => taps['bookmark'] = taps['bookmark']! + 1,
          ),
        ),
        const SizedBox(height: 12),
        FloatingActionButton(
          heroTag: null,
          onPressed: () {},
          child: InkResponse(
            key: const Key('like'),
            onTap: () => taps['like'] = taps['like']! + 1,
            child: const Icon(Icons.favorite),
          ),
        ),
      ],
    ),
  );

  for (final (String label, TextDirection direction) in [
    ('right-handed', TextDirection.ltr),
    ('left-handed', TextDirection.rtl),
  ]) {
    testWidgets('§425 detail +, bookmark, like respond collapsed ($label)', (
      tester,
    ) async {
      collapsed(tester);
      final Map<String, int> taps = {'plus': 0, 'bookmark': 0, 'like': 0};
      await tester.pumpWidget(wrap(detailStack(taps), direction: direction));
      await tester.pumpAndSettle();

      for (final String key in ['plus', 'bookmark', 'like']) {
        await tester.tap(find.byKey(Key(key)));
        await tester.pump();
        expect(taps[key], 1, reason: '$key FAB must activate');
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('§425 plain FAB activates at every standard location', (
    tester,
  ) async {
    collapsed(tester);
    for (final FloatingActionButtonLocation location in [
      FloatingActionButtonLocation.endFloat,
      FloatingActionButtonLocation.centerFloat,
      FloatingActionButtonLocation.startFloat,
      FloatingActionButtonLocation.endDocked,
      FloatingActionButtonLocation.centerDocked,
      FloatingActionButtonLocation.startDocked,
    ]) {
      int taps = 0;
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: const Center(child: Text('page')),
            bottomNavigationBar: const SizedBox(height: 56),
            floatingActionButtonLocation: location,
            floatingActionButton: FloatingActionButton(
              key: const Key('fab'),
              onPressed: () => taps++,
              child: const Icon(Icons.add),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fab')));
      await tester.pump();
      expect(taps, 1, reason: 'FAB at $location must activate');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('§425 dropdown whole row: text, chevron and corners open', (
    tester,
  ) async {
    collapsed(tester);
    int taps = 0;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          appBar: AppBar(
            actions: [
              DropdownZoneButton(
                key: const Key('dropdown'),
                tooltip: 'Source',
                onTap: () => taps++,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.image, size: 26),
                    SizedBox(width: 8),
                    Text('e621'),
                    SizedBox(width: 2),
                    Icon(Icons.keyboard_arrow_down, size: 18),
                  ],
                ),
              ),
            ],
          ),
          body: const Center(child: Text('page')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Rect rect = tester.getRect(find.byKey(const Key('dropdown')));
    expect(rect.width, greaterThanOrEqualTo(66));
    expect(rect.height, greaterThanOrEqualTo(48));
    expect(rect.right, closeTo(390, 1));
    for (final Offset point in [
      rect.topLeft + const Offset(3, 3),
      rect.center,
      rect.bottomRight - const Offset(3, 3),
    ]) {
      await tester.tapAt(point);
      await tester.pump();
    }
    expect(taps, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§425 mobile category buttons full width, many scroll', (
    tester,
  ) async {
    collapsed(tester);
    await tester.pumpWidget(
      env.app(
        wrap(
          Scaffold(
            body: Column(
              children: [
                ChangeNotifierProvider<GalleryContentTypeController>(
                  create: (_) => GalleryContentTypeController(),
                  child: const GalleryContentTypeBar(),
                ),
                CategorySegmentedButton<int>(
                  segments: const [
                    (value: 0, label: 'All', icon: Icons.apps),
                    (value: 1, label: 'Characters', icon: Icons.pets),
                    (value: 2, label: 'Stories', icon: Icons.menu_book),
                    (value: 3, label: 'Comics', icon: Icons.auto_stories),
                    (value: 4, label: 'Lore', icon: Icons.public),
                    (value: 5, label: 'Missions', icon: Icons.flag),
                  ],
                  selected: 0,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Gallery chips: first at the left padding, row is
    // horizontally scrollable, chips share the full width.
    final Rect all = tester.getRect(find.widgetWithText(ChoiceChip, 'All'));
    final Rect image = tester.getRect(find.widgetWithText(ChoiceChip, 'Image'));
    expect(all.left, closeTo(64, 2)); // rail 48 + padding 16
    expect(all.width, closeTo(image.width, 1));
    expect(find.byType(SingleChildScrollView), findsWidgets);
    // Segmented categories stretch to the content width.
    final Rect segmented = tester.getRect(
      find.byType(CategorySegmentedButton<int>),
    );
    expect(segmented.left, closeTo(48, 1));
    expect(segmented.width, closeTo(342, 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('§425 source button whole top-end zone is clickable', (
    tester,
  ) async {
    collapsed(tester);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      env.app(
        NavigationProvider(
          destinations: [
            NamedRouterDrawerDestination(
              name: 'Home',
              icon: const Icon(Icons.home),
              path: '/',
              builder: (_) => const Scaffold(body: Text('home')),
            ),
          ],
          child: RouterDrawerMenuLayout(
            navigatorKey: navigatorKey,
            child: const Scaffold(
              appBar: DefaultAppBar(title: Text('Gallery')),
              body: Center(child: Text('detail')),
            ),
          ),
        ),
        providers: [
          Provider<AppStorage>.value(value: env.client.storage),
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
          ChangeNotifierProvider<TraitsClient>.value(
            value: TraitsClient(database: env.sqlite),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final Finder button = find.byKey(const Key('identity-switcher-button'));
    expect(button, findsOneWidget);
    final Rect rect = tester.getRect(button);
    // Large hit area, reaching the top-end edge of the
    // content beside the rail (390 wide screen).
    expect(rect.width, greaterThanOrEqualTo(66));
    expect(rect.height, greaterThanOrEqualTo(48));
    expect(rect.right, closeTo(390, 1));

    // Tap the far corner of the zone, not the icon.
    await tester.tapAt(rect.topLeft + const Offset(3, 3));
    // Sheet stream/loading indicator never settles in
    // fake async; pump the opening animation only.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Sources'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // §425: Manage accounts at the bottom of the source
    // selector sheet responds in collapsed mode too (it
    // sits in the same bottom strip as the detail FABs).
    await tester.scrollUntilVisible(
      find.text('Manage accounts'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    await tester.tap(find.text('Manage accounts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(IdentitiesPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Run out timers so the test binding does not hang
    // on teardown.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
