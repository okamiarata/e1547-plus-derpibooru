import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §238: Fiction Home shows the newest Fiction comics (it
/// had Stories and Lore / Wiki but no Comics section, so new
/// comics never appeared there).
void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    await CreatorComicsStore.add(
      const CreatorComic(
        id: 'comic-fiction-238',
        title: 'New Fiction Comic 238',
        scope: 'fiction',
      ),
    );
    await CreatorComicsStore.add(
      const CreatorComic(id: 'comic-creator-238', title: 'Creator Comic 238'),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('Fiction Home lists new Fiction comics only', (tester) async {
    tester.view.physicalSize = const Size(800, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CharactersHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);

    expect(find.text('Comics'), findsOneWidget);
    expect(find.textContaining('New Fiction Comic 238'), findsOneWidget);
    expect(find.textContaining('Creator Comic 238'), findsNothing);
  });
}
