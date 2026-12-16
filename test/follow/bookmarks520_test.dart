import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../_support/harness.dart';

void main() {
  late AppDatabase sqlite;
  late Client client;
  late Settings settings;

  setUpAll(() async {
    await initializeTestApp();
    sqlite = AppDatabase(NativeDatabase.memory());
  });
  tearDownAll(() => sqlite.close());

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = Settings(await SharedPreferences.getInstance());
    client = Client(
      identity: const Identity(
        id: 1,
        host: 'e621.net',
        username: null,
        headers: null,
      ),
      traits: ValueNotifier(
        const Traits(
          id: 1,
          userId: null,
          denylist: [],
          homeTags: '',
          avatar: null,
          perPage: null,
        ),
      ),
      storage: AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: CachedQuery.asNewInstance(),
        sqlite: sqlite,
      ),
    );
  });

  testWidgets('§520 bookmark category rows full width, equal parts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Client>.value(value: client),
          Provider<Settings>.value(value: settings),
        ],
        child: const MaterialApp(home: FollowsBookmarkPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Content padding is 16 each side: rows span 400-32.
    final Finder source = find.byType(SegmentedButton<bool>);
    final Finder sort = find.byType(SegmentedButton<LocalBookmarkSort>);
    expect(source, findsOneWidget);
    expect(sort, findsOneWidget);
    expect(tester.getSize(source).width, closeTo(368, 1));
    expect(tester.getSize(sort).width, closeTo(368, 1));
    expect(tester.getTopLeft(source).dx, closeTo(16, 1));
    expect(tester.getTopLeft(sort).dx, closeTo(16, 1));

    // Equal parts: segment label centers split the row evenly.
    final double thisCx = tester.getCenter(find.text('This source')).dx;
    final double allCx = tester.getCenter(find.text('All sources')).dx;
    expect(thisCx, closeTo(16 + 368 / 4, 2));
    expect(allCx, closeTo(16 + 368 * 3 / 4, 2));
    final double newestCx = tester.getCenter(find.text('Newest')).dx;
    final double oldestCx = tester.getCenter(find.text('Oldest')).dx;
    final double artistCx = tester.getCenter(find.text('Artist')).dx;
    expect(newestCx, closeTo(16 + 368 / 6, 2));
    expect(oldestCx, closeTo(16 + 368 / 2, 2));
    expect(artistCx, closeTo(16 + 368 * 5 / 6, 2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 10));
  });
}
