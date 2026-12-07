import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/images.dart';

/// Drawer gating for the FurryAPI Random Image entry: it is a
/// section of the Fursuit Database source, so it shows only in
/// viewer mode while the db.fursuit.me identity is active —
/// never for another source, never in another mode.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late RouterDrawerController controller;
  late IdentityClient identities;
  late Identity testerIdentity;
  late Identity fursuitIdentity;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    identities = IdentityClient(database: env.sqlite);
    testerIdentity = await identities.add(
      IdentityRequest(host: env.fake.url, username: 'tester'),
    );
    await identities.activate(testerIdentity.id);
    fursuitIdentity = await identities.add(
      const IdentityRequest(host: 'https://db.fursuit.me'),
    );
  });

  tearDownAll(() async {
    identities.dispose();
    await env.dispose();
  });

  setUp(() {
    controller = RouterDrawerController(destinations: rootDestintations);
  });

  /// A bare Scaffold holding just the drawer, like the feeds
  /// navigation test: the entries depend only on the mode and
  /// the active identity.
  Widget wrapDrawerOnly() => MultiProvider(
    providers: [
      Provider<Client>.value(value: env.client),
      Provider<Settings>.value(value: env.settings),
      ChangeNotifierProvider<RouterDrawerController>.value(value: controller),
      ChangeNotifierProvider<IdentityClient>.value(value: identities),
      Provider<AppStorage>.value(value: storage),
      Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
      Provider<AnyRouteObserver>.value(value: env.routeObserver),
      ChangeNotifierProvider<VideoService>.value(value: env.videos),
    ],
    child: MaterialApp(
      home: Scaffold(
        appBar: AppBar(),
        drawer: const RouterDrawer(),
        body: const SizedBox(),
      ),
    ),
  );

  Future<void> openDrawer(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
  }

  testWidgets('hidden while another source is active', (tester) async {
    env.settings.drawerMode.value = DrawerMode.viewer;
    await tester.runAsync(() => identities.activate(testerIdentity.id));
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);
    expect(find.text('Random Image'), findsNothing);
  });

  testWidgets('shown while the Fursuit Database is active', (tester) async {
    env.settings.drawerMode.value = DrawerMode.viewer;
    await tester.runAsync(() => identities.activate(fursuitIdentity.id));
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);
    expect(find.text('Random Image'), findsOneWidget);
  });

  testWidgets('hidden outside viewer mode even on Fursuit Database', (
    tester,
  ) async {
    env.settings.drawerMode.value = DrawerMode.creator;
    await tester.runAsync(() => identities.activate(fursuitIdentity.id));
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);
    expect(find.text('Random Image'), findsNothing);
  });
}
