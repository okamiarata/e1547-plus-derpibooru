import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';
import '../_support/images.dart';

/// §385 Fiction Gallery Favourites & Bookmarks: Characters
/// (F-List favourites/bookmarks only) and Writing (writing
/// favourites/bookmarks from the other Gallery sources),
/// Favourites/Bookmarks separate inside each, no recents.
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
  });

  testWidgets('§385 Characters/Writing with Fav/Bookmarks', (tester) async {
    await tester.pumpWidget(
      env.app(
        const FictionGalleryFavouritesPage(),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<IdentityClient>.value(
            value: IdentityClient(database: env.sqlite),
          ),
          Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Gallery Favourites & Bookmarks'), findsOneWidget);
    expect(find.text('Characters'), findsOneWidget);
    expect(find.text('Writing'), findsOneWidget);
    // Identical copy of Feeds: Favourites/Bookmarks on
    // top, Characters/Writing below (Multimedia:
    // Music/Video); panels hide their own segmented.
    expect(
      find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('Favourites'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('Bookmarks'),
      ),
      findsOneWidget,
    );
    expect(find.byType(SegmentedButton<int>), findsOneWidget);
    expect(find.byType(SegmentedButton<FictionGalleryTab>), findsOneWidget);
    expect(find.byType(SegmentedButton<FListImportTab>), findsNothing);

    await tester.tap(find.text('Writing'));
    await env.settle(tester, animating: true);
    // Writing = §357 panel under the same top segmented.
    expect(
      find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('Favourites'),
      ),
      findsOneWidget,
    );
    expect(find.byType(SegmentedButton<FanficSavedTab>), findsNothing);
    expect(find.byType(SegmentedButton<int>), findsOneWidget);
    // §578: Characters favourites really load now; dispose
    // and pump past their timers.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
