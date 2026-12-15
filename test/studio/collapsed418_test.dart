import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';
import '../_support/images.dart';

/// §418: with the collapsed menu active, tapping the rail
/// profile photo did nothing and the swap-source arrows in
/// the unrolled header did nothing. The one menu lives in
/// MaterialApp's builder, above the Navigator, so
/// Navigator.of in menu children threw. The menu now
/// exposes its Navigator (MenuNavigatorScope): the photo
/// opens the profile, the arrows open the source selector.
void main() {
  late TestEnvironment env;
  late IdentityClient identities;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    identities = IdentityClient(database: env.sqlite);
    final Identity tester = await identities.add(
      IdentityRequest(host: env.fake.url, username: 'tester'),
    );
    await identities.activate(tester.id);
  });

  tearDownAll(() async {
    identities.dispose();
    await env.dispose();
  });

  Widget wrap(GlobalKey<NavigatorState> navigatorKey) => MultiProvider(
    providers: [
      Provider<Client>.value(value: env.client),
      Provider<AppStorage>.value(value: env.client.storage),
      Provider<Settings>.value(value: env.settings),
      ChangeNotifierProvider<IdentityClient>.value(value: identities),
      ChangeNotifierProvider<TraitsClient>.value(
        value: TraitsClient(database: env.sqlite),
      ),
      Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
      NavigationProvider(
        destinations: [
          NamedRouterDrawerDestination(
            name: 'Home',
            icon: const Icon(Icons.home),
            path: '/',
            builder: (_) => const Scaffold(body: Text('home page')),
          ),
        ],
        drawerHeader: (context) => const CurrentIdentityTile(),
        drawerRailAvatar: (context) => const UserRailAvatar(),
      ),
    ],
    child: MaterialApp(
      navigatorKey: navigatorKey,
      // Like the app: the one menu wraps the Navigator
      // from MaterialApp's builder, above it.
      builder: (context, child) =>
          RouterDrawerMenuLayout(navigatorKey: navigatorKey, child: child!),
      home: const Scaffold(body: Center(child: Text('content'))),
    ),
  );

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

  testWidgets('§418 rail profile photo opens the profile', (tester) async {
    collapsed(tester);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(wrap(navigatorKey));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(UserRailAvatar));
    await tester.pumpAndSettle();

    expect(find.byType(UserLoadingPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('§418 swap arrows open the source selector', (tester) async {
    collapsed(tester);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(wrap(navigatorKey));
    await tester.pumpAndSettle();

    // Unroll the one menu; the header identity tile shows.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.swap_horiz), findsOneWidget);

    await tester.tap(find.byIcon(Icons.swap_horiz));
    await tester.pumpAndSettle();

    expect(find.text('Sources'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('§418 tapping outside the open menu closes it', (tester) async {
    collapsed(tester);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(wrap(navigatorKey));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(drawerExpandedSwitch.value, isTrue);
    expect(find.byIcon(Icons.menu_open), findsOneWidget);

    // Outside the unrolled menu (menu is ~304 wide).
    await tester.tapAt(const Offset(370, 400));
    await tester.pumpAndSettle();

    expect(drawerExpandedSwitch.value, isFalse);
    expect(find.byIcon(Icons.menu_open), findsNothing);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
    expect(tester.takeException(), isNull);
  });
}
