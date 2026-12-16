import 'package:cached_network_image/cached_network_image.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/harness.dart';
import '../../_support/images.dart';

Follow sampleFollow({
  String? thumbnail,
  int? latest,
  String tags = 'canine',
  int unseen = 0,
}) => Follow(
  id: 1,
  tags: tags,
  title: null,
  alias: null,
  type: FollowType.bookmark,
  latest: latest,
  unseen: unseen,
  thumbnail: thumbnail,
  updated: null,
);

void main() {
  late Client client;
  late ValueNotifier<Traits> traits;
  late AppDatabase sqlite;

  setUpAll(() async {
    await initializeTestApp();
    sqlite = AppDatabase(NativeDatabase.memory());
  });

  tearDownAll(() => sqlite.close());

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    traits = ValueNotifier(
      const Traits(
        id: 1,
        userId: null,
        denylist: [],
        homeTags: '',
        avatar: null,
        perPage: null,
      ),
    );
    client = Client(
      identity: const Identity(
        id: 1,
        host: 'e621.net',
        username: null,
        headers: null,
      ),
      traits: traits,
      storage: AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: CachedQuery.asNewInstance(),
        sqlite: sqlite,
      ),
    );
  });

  tearDown(() => traits.dispose());

  Future<void> show(WidgetTester tester, Follow follow) => tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<Client>.value(value: client),
        Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 200, child: FollowTile(follow: follow)),
          ),
        ),
      ),
    ),
  );

  group('FollowTile', () {
    displayTest('shows a placeholder icon without a thumbnail', (tester) async {
      await show(tester, sampleFollow(latest: 10));

      expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    });

    displayTest(
      '§589 name and status sit on the translucent strip, unclipped',
      (tester) async {
        await show(
          tester,
          sampleFollow(
            latest: 10,
            thumbnail: '/preview/10',
            tags: 'my_little_pony',
            unseen: 80,
          ),
        );

        expect(find.byType(ElementTile), findsOneWidget);
        final Rect tile = tester.getRect(find.byType(ElementTile));
        // 200 wide post tile, 1/1.2 — text inside it, not below.
        expect(tile.height, closeTo(240, 0.1));
        for (final String text in ['my little pony', '80+ new posts']) {
          final Rect rect = tester.getRect(find.text(text));
          expect(tile.contains(rect.topLeft), isTrue, reason: text);
          expect(tile.contains(rect.bottomRight), isTrue, reason: text);
          expect(rect.bottom, lessThanOrEqualTo(tile.bottom));
        }
        // Strip ⋮ is white, class bubble is the tag icon.
        final Icon menu = tester.widget<Icon>(find.byIcon(Icons.more_vert));
        expect(menu.color, Colors.white);
        expect(find.byIcon(Icons.sell), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    displayTest('shows the thumbnail when it has one', (tester) async {
      await show(tester, sampleFollow(latest: 10, thumbnail: '/preview/10'));

      expect(
        tester
            .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
            .imageUrl,
        '/preview/10',
      );
    });
  });
}
