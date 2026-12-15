import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §427: Streaming sources are not chips inside the
/// section; the sources button at the top opens the
/// bottom sheet (like Feeds/Gallery) with the sources,
/// Add source and Manage sources.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StreamingSourcesRepository sources;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    sources = StreamingSourcesRepository(database: env.sqlite);
    await sources.add(
      const StreamingSource(
        name: 'My Jellyfin',
        kind: StreamingSourceKind.jellyfin,
        baseUrl: 'https://jelly.example.com',
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§427 sources button opens sheet, no chips in section', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const PlaylistPage(
          title: 'Streaming',
          initialSection: PlaylistSection.streaming,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    // No source chips/panel inside the section.
    expect(find.text('My Jellyfin'), findsNothing);
    expect(find.byType(InputChip), findsNothing);
    expect(find.textContaining('My servers'), findsNothing);
    // Sources button at the top opens the bottom sheet.
    await tester.tap(find.byTooltip('Sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Sources'), findsWidgets);
    expect(find.text('My Jellyfin'), findsOneWidget);
    expect(find.text('Add source'), findsOneWidget);
    expect(find.text('Manage sources'), findsOneWidget);
    // Manage reveals removal; deleting drops the source.
    await tester.tap(find.text('Manage sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Done'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove source'));
    await env.settle(tester, animating: true);
    expect(find.text('My Jellyfin'), findsNothing);
    expect(await sources.all(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§428 Multimedia Home sources button opens sheet', (
    tester,
  ) async {
    await sources.add(
      const StreamingSource(
        name: 'Home Jellyfin',
        kind: StreamingSourceKind.jellyfin,
        baseUrl: 'https://home.example.com',
      ),
    );
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const MultimediaHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Multimedia Home'), findsOneWidget);
    // §428: the sources button is at the top of Home too,
    // not only inside the Multimedia sections.
    expect(find.byTooltip('Sources'), findsOneWidget);
    expect(find.text('Home Jellyfin'), findsNothing);
    await tester.tap(find.byTooltip('Sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Sources'), findsWidgets);
    expect(find.text('Home Jellyfin'), findsOneWidget);
    expect(find.text('Add source'), findsOneWidget);
    expect(find.text('Manage sources'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
