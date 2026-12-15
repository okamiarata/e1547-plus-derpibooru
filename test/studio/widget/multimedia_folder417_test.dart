import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §417: inside a Multimedia section, creating a folder
/// makes it directly that section's type, without asking
/// Audio/Video/Radio/Streaming first.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late PlaylistRepository playlists;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    playlists = PlaylistRepository(database: env.sqlite);
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§417 folder in Video section is video, no type sheet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const PlaylistPage(
          title: 'Video',
          initialSection: PlaylistSection.video,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('New playlist folder'));
    await env.settle(tester, animating: true);
    // No type question: straight to the name dialog.
    expect(find.text('Audio folder'), findsNothing);
    expect(find.text('Video folder'), findsNothing);
    expect(find.text('New playlist folder'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Clips',
    );
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);
    expect(find.text('Clips'), findsWidgets);
    final List<PlaylistFolder> folders = await playlists.allFolders();
    expect(folders.single.name, 'Clips');
    expect(folders.single.kind, 'video');
    expect(tester.takeException(), isNull);
  });
}
