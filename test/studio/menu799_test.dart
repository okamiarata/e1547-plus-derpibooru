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

/// §799 (Okami 2026-12-20 09:56 CST: «El menu de la app
/// desaparecio»): after Anikoto fullscreen, Home had
/// neither the collapsed rail nor a hamburger. The
/// fullscreen menu hold was written absolutely by the
/// playback page while the detail frame counted, so a
/// hold could outlive fullscreen. Holds are counted per
/// owner now, and a normal page always gets its ☰ back
/// while a hold is active.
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

  setUp(() {
    fullscreenMenuHiddenCount.value = 0;
    drawerCollapsedSwitch.value = false;
    drawerExpandedSwitch.value = false;
  });

  tearDown(() {
    fullscreenMenuHiddenCount.value = 0;
    drawerCollapsedSwitch.value = false;
    drawerExpandedSwitch.value = false;
  });

  test('§799 menu holds are counted per owner', () {
    final FullscreenMenuHide frame = FullscreenMenuHide();
    final FullscreenMenuHide page = FullscreenMenuHide();

    frame.set(true);
    page.set(true);
    expect(fullscreenMenuHiddenCount.value, 2);

    // One owner leaving fullscreen must not restore the
    // menu under the other, nor leave it hidden after.
    page.release();
    expect(fullscreenMenuHiddenCount.value, 1);
    frame.release();
    expect(fullscreenMenuHiddenCount.value, 0);

    // Double release / repeated set never drift.
    frame.release();
    page.set(true);
    page.set(true);
    expect(fullscreenMenuHiddenCount.value, 1);
    page.release();
    expect(fullscreenMenuHiddenCount.value, 0);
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
      builder: (context, child) =>
          RouterDrawerMenuLayout(navigatorKey: navigatorKey, child: child!),
      home: const Scaffold(
        appBar: DefaultAppBar(
          title: Text('Anikoto'),
          showIdentitySwitcher: false,
        ),
        body: Center(child: Text('content')),
      ),
    ),
  );

  testWidgets('§799 stale fullscreen hold: ☰ returns and restores menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;

    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(wrap(navigatorKey));
    await tester.pumpAndSettle();
    // Rail carries the only hamburger normally.
    expect(find.byIcon(Icons.menu), findsOneWidget);

    // A fullscreen hold outlives fullscreen (the bug):
    // rail hides, but the app bar hamburger must return.
    fullscreenMenuHiddenCount.value = 1;
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(find.text('content'), findsOneWidget);

    // Tapping it clears the stale hold and unrolls the
    // one menu; the rail hamburger is the only ☰ again.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(fullscreenMenuHiddenCount.value, 0);
    expect(drawerExpandedSwitch.value, true);
    expect(find.byIcon(Icons.menu_open), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
    expect(tester.takeException(), isNull);
  });
}
