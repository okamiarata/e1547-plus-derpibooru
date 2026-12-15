import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/posts.dart';

Post writingPost({
  required int id,
  required String url,
  Rating rating = Rating.s,
  String ext = 'txt',
  Map<String, List<String>> tags = const {},
}) => samplePost(id: id, ext: ext, rating: rating, tags: tags).copyWith(
  description: 'Night Tale $id',
  sources: [url],
  uploaderName: 'someone',
);

void main() {
  drawerRail359Tests();
  drawerRail360Tests();
  drawerRail371Tests();
  drawerRail374Tests();
  test('§356 local F-List bookmarks dedupe by character', () {
    LocalPostBookmark record(
      String url,
      int id, {
      String host = 'f-list.net',
    }) => LocalPostBookmark(
      host: host,
      url: url,
      bookmarkedAt: DateTime.utc(2026),
      post: samplePost(id: id),
    );
    final List<FListSearchResult> results = fListLocalBookmarkCharacters([
      record('https://www.f-list.net/c/Alpha%20Wolf/', 1),
      record('https://www.f-list.net/c/alpha%20wolf/', 2),
      record('https://www.f-list.net/c/Beta/', 3),
      record('https://www.f-list.net/c/Gamma/', 4, host: 'example.com'),
    ]);
    expect(results.map((r) => r.name), ['Alpha Wolf', 'Beta']);
  });

  test('§357 only exact writing favourites are offered', () {
    final List<WritingGalleryCandidate> candidates =
        writingCandidatesFromFavourites([
          (
            host: 'https://www.deviantart.com',
            post: writingPost(
              id: 1,
              url: 'https://www.deviantart.com/someone/art/Night-Tale-1',
            ),
          ),
          // A favourited image on a writing source never qualifies.
          (
            host: 'https://www.deviantart.com',
            post: writingPost(
              id: 2,
              ext: 'jpg',
              url: 'https://www.deviantart.com/someone/art/Picture-2',
            ),
          ),
          (
            host: 'https://www.pixiv.net',
            post: writingPost(
              id: 3,
              url: 'https://www.pixiv.net/novel/show.php?id=3',
            ),
          ),
          // Writing without an exact Stories importer is not offered.
          (
            host: 'https://inkbunny.net',
            post: writingPost(id: 4, url: 'https://inkbunny.net/s/4'),
          ),
          (
            host: 'https://www.wilddream.net',
            post: writingPost(
              id: 5,
              url: 'https://www.wilddream.net/journal/view/5',
            ),
          ),
        ]);
    expect(candidates.map((c) => c.sourceLabel), [
      'DeviantArt',
      'Pixiv',
      'WildDream',
    ]);
    expect(
      galleryWritingImportIdentityForUrl(
        'https://www.wilddream.net/journal/view/5',
      )?.source,
      wildDreamSource,
    );
  });

  test('§357 NSFW hides and prohibited never paints', () {
    final List<({String host, Post post})> items = [
      (
        host: 'https://www.pixiv.net',
        post: writingPost(
          id: 1,
          rating: Rating.e,
          url: 'https://www.pixiv.net/novel/show.php?id=1',
        ),
      ),
      (
        host: 'https://www.pixiv.net',
        post: writingPost(
          id: 2,
          rating: Rating.e,
          tags: const {
            'general': ['loli', 'r18'],
          },
          url: 'https://www.pixiv.net/novel/show.php?id=2',
        ),
      ),
    ];
    expect(writingCandidatesFromFavourites(items, nsfwHidden: true), isEmpty);
    expect(writingCandidatesFromFavourites(items).map((c) => c.url), [
      'https://www.pixiv.net/novel/show.php?id=1',
    ]);
  });

  test('§357 bookmarks offer only local writing, deduped', () {
    LocalPostBookmark record(String host, String url, Post post) =>
        LocalPostBookmark(
          host: host,
          url: url,
          bookmarkedAt: DateTime.utc(2026),
          post: post,
        );
    final Post story = writingPost(id: 7, url: 'https://sofurry.com/s/abc123');
    final List<WritingGalleryCandidate> candidates =
        writingCandidatesFromBookmarks([
          record('sofurry.com', 'https://sofurry.com/s/abc123', story),
          record('sofurry.com', 'https://sofurry.com/s/abc123', story),
          record(
            'sofurry.com',
            'https://sofurry.com/s/pic',
            writingPost(id: 8, ext: 'jpg', url: 'https://sofurry.com/s/pic'),
          ),
          record(
            'e621.net',
            'https://e621.net/posts/9',
            writingPost(id: 9, url: 'https://e621.net/posts/9'),
          ),
        ]);
    expect(candidates, hasLength(1));
    expect(candidates.single.sourceLabel, 'SoFurry');
  });

  testWidgets('§358 Wishlist icon is a cart with a heart', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: WishlistIcon())),
    );
    expect(find.byIcon(Icons.shopping_cart_outlined), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(wishlistIconData, Icons.shopping_cart_outlined);
  });
}

void drawerRail359Tests() {
  testWidgets('§373 one menu unrolls rail to full and back', (tester) async {
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    bool? collapsed;
    setDrawerCollapsed = (value) {
      collapsed = value;
      drawerCollapsedSwitch.value = value;
    };
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
    addTearDown(() {
      setDrawerCollapsed = null;
      drawerCollapsedSwitch.value = false;
      drawerExpandedSwitch.value = false;
    });
    await tester.pumpWidget(
      NavigationProvider(
        destinations: [
          NamedRouterDrawerDestination(
            path: '/',
            name: 'Home',
            icon: const Icon(Icons.home),
            group: 'a',
            builder: (context) => const Scaffold(body: Text('home page')),
          ),
          NamedRouterDrawerDestination(
            path: '/wishlist',
            name: 'Wishlist',
            icon: const WishlistIcon(),
            group: 'b',
            builder: (context) => const Scaffold(body: Text('wishlist page')),
          ),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) =>
              RouterDrawerMenuLayout(navigatorKey: navigatorKey, child: child!),
          routes: {
            '/': (context) => const AdaptiveScaffold(
              drawer: RouterDrawer(),
              body: Text('content', key: Key('menu-content')),
            ),
            '/wishlist': (context) =>
                const Scaffold(body: Text('wishlist page')),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Rail form: icons only, content beside it.
    expect(find.text('Home'), findsNothing);
    expect(find.byTooltip('Wishlist'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const Key('menu-content'))).dx, 72);
    await tester.tap(find.byTooltip('Wishlist'));
    await tester.pumpAndSettle();
    expect(find.text('wishlist page'), findsOneWidget);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    // §373: hamburger unrolls the SAME menu inline — animated
    // width, destinations once, no overlay Drawer beside rail.
    await tester.tap(find.byTooltip('Open menu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    final double midDx = tester
        .getTopLeft(find.byKey(const Key('menu-content')))
        .dx;
    expect(midDx, greaterThan(72));
    expect(midDx, lessThan(304));
    await tester.pumpAndSettle();
    expect(find.text('Expand menu'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Wishlist'), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);
    expect(tester.getTopLeft(find.byKey(const Key('menu-content'))).dx, 304);
    expect(collapsed, isNull);
    // Close returns the same menu to the rail.
    await tester.tap(find.byTooltip('Close menu'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsNothing);
    expect(find.byTooltip('Open menu'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const Key('menu-content'))).dx, 72);
    // Choosing a destination also returns to the rail.
    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wishlist'));
    await tester.pumpAndSettle();
    expect(find.text('wishlist page'), findsOneWidget);
    expect(drawerExpandedSwitch.value, isFalse);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    // Expand menu (mode/preference) only from expanded form.
    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expand menu'));
    await tester.pumpAndSettle();
    expect(collapsed, isFalse);
    expect(find.byTooltip('Open menu'), findsNothing);
    expect(tester.getTopLeft(find.byKey(const Key('menu-content'))).dx, 0);
  });
}

void drawerRail360Tests() {
  Future<void> pumpRail(WidgetTester tester, Size surface) async {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      NavigationProvider(
        destinations: [
          NamedRouterDrawerDestination(
            path: '/',
            name: 'Home',
            icon: const Icon(Icons.home),
            group: 'a',
            builder: (context) => const Scaffold(body: Text('home page')),
          ),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          home: Scaffold(
            body: Row(
              children: [
                RouterDrawerRail(navigatorKey: navigatorKey),
                Expanded(
                  child: Builder(
                    builder: (context) => Text(
                      'content ${MediaQuery.sizeOf(context).width}',
                      key: const Key('rail-content'),
                    ),
                  ),
                ),
              ],
            ),
            floatingActionButton: FloatingActionButton(
              onPressed: () {},
              child: const Icon(Icons.add),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('§360 phone rail is thin, beside adapted content', (
    tester,
  ) async {
    await pumpRail(tester, const Size(390, 800));
    expect(RouterDrawerRail.widthForWidth(390), 48);
    expect(RouterDrawerRail.iconSizeForWidth(390), 20);
    final Finder rail = find.byType(RouterDrawerRail);
    expect(tester.getSize(rail).width, 48);
    // Content starts right beside the rail, never under it,
    // and only gets the remaining width.
    final Finder content = find.byKey(const Key('rail-content'));
    expect(tester.getTopLeft(content).dx, 48);
    expect(tester.getSize(content).width, lessThanOrEqualTo(390 - 48));
    // Smaller icon, still a 48dp accessible tap target.
    expect(tester.getSize(find.byIcon(Icons.home)), const Size(20, 20));
    final Size target = tester.getSize(find.byTooltip('Home'));
    expect(target.height, greaterThanOrEqualTo(48));
    expect(target.width, 48);
    // FAB stays inside the content area, not under the rail.
    final Finder fab = find.byType(FloatingActionButton);
    expect(tester.getTopLeft(fab).dx, greaterThanOrEqualTo(48));
    expect(tester.getBottomRight(fab).dx, lessThanOrEqualTo(390));
  });

  testWidgets('§360 wide rail keeps normal width and icons', (tester) async {
    await pumpRail(tester, const Size(1200, 800));
    expect(RouterDrawerRail.widthForWidth(1200), 80);
    expect(RouterDrawerRail.iconSizeForWidth(1200), 26);
    expect(tester.getSize(find.byType(RouterDrawerRail)).width, 80);
    expect(tester.getTopLeft(find.byKey(const Key('rail-content'))).dx, 80);
  });
}

void drawerRail371Tests() {
  testWidgets('§371 rail keeps accent icons on theme background', (
    tester,
  ) async {
    const Color accent = Color(0xFFFFB300);
    const Color background = Color(0xFF050505);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    final RouterDrawerController controller = RouterDrawerController(
      destinations: [
        NamedRouterDrawerDestination(
          path: '/',
          name: 'Home',
          icon: const Icon(Icons.home),
          group: 'a',
          builder: (context) => const Scaffold(body: Text('home page')),
        ),
        NamedRouterDrawerDestination(
          path: '/wishlist',
          name: 'Wishlist',
          icon: const WishlistIcon(),
          group: 'b',
          builder: (context) => const Scaffold(body: Text('wishlist page')),
        ),
      ],
    );
    controller.setDrawerSelectionPath('/');
    await tester.pumpWidget(
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: controller,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: background,
            colorScheme: const ColorScheme.dark(
              primary: accent,
              surface: Color(0xFF424242),
            ),
          ),
          home: Scaffold(
            body: Row(
              children: [
                RouterDrawerRail(navigatorKey: navigatorKey),
                const Expanded(child: Text('content')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final Finder rail = find.byType(RouterDrawerRail);
    final Material material = tester.widget<Material>(
      find.descendant(of: rail, matching: find.byType(Material)).first,
    );
    expect(material.color, background);
    final List<IconButton> buttons = tester
        .widgetList<IconButton>(
          find.descendant(of: rail, matching: find.byType(IconButton)),
        )
        .toList();
    expect(buttons, hasLength(3));
    expect(buttons.every((button) => button.color == accent), isTrue);
    // Selected Home keeps the accent on an accent wash.
    final ButtonStyle selectedStyle = buttons[1].style!;
    expect(selectedStyle.foregroundColor!.resolve(<WidgetState>{}), accent);
    expect(
      selectedStyle.backgroundColor!.resolve(<WidgetState>{}),
      accent.withValues(alpha: 0.18),
    );
    // The effective IconTheme (what plain and custom glyphs
    // paint with) is the accent, never the black fallback.
    final IconThemeData homeTheme = IconTheme.of(
      tester.element(find.byIcon(Icons.home)),
    );
    expect(homeTheme.color, accent);
    final IconThemeData wishlistTheme = IconTheme.of(
      tester.element(find.byIcon(Icons.shopping_cart_outlined)),
    );
    expect(wishlistTheme.color, accent);
  });
}

void drawerRail374Tests() {
  Future<void> pumpMenu(WidgetTester tester, Size surface) async {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
    addTearDown(() {
      drawerCollapsedSwitch.value = false;
      drawerExpandedSwitch.value = false;
    });
    await tester.pumpWidget(
      NavigationProvider(
        destinations: [
          NamedRouterDrawerDestination(
            path: '/',
            name: 'Home',
            icon: const Icon(Icons.home),
            builder: (context) => const Scaffold(body: Text('home page')),
          ),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) =>
              RouterDrawerMenuLayout(navigatorKey: navigatorKey, child: child!),
          routes: {
            '/': (context) => const Scaffold(
              body: Text('content', key: Key('menu374-content')),
            ),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double contentDx(WidgetTester tester) =>
      tester.getTopLeft(find.byKey(const Key('menu374-content'))).dx;

  testWidgets('§374 phone grows to original menu, shrinks to thin rail', (
    tester,
  ) async {
    await pumpMenu(tester, const Size(390, 800));
    expect(contentDx(tester), 48);
    expect(tester.getSize(find.byIcon(Icons.home)), const Size(20, 20));
    expect(find.text('Home'), findsNothing);
    await tester.tap(find.byTooltip('Open menu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // Mid-animation: width, icon and label all in between.
    expect(contentDx(tester), greaterThan(48));
    expect(contentDx(tester), lessThan(304));
    final double midIcon = tester.getSize(find.byIcon(Icons.home)).width;
    expect(midIcon, greaterThan(20));
    expect(midIcon, lessThan(24));
    final Opacity label = tester.widget<Opacity>(
      find.ancestor(of: find.text('Home'), matching: find.byType(Opacity)),
    );
    expect(label.opacity, greaterThan(0));
    expect(label.opacity, lessThan(1));
    await tester.pumpAndSettle();
    // Expanded = original menu size, full-size icons/text.
    expect(contentDx(tester), 304);
    expect(tester.getSize(find.byIcon(Icons.home)), const Size(24, 24));
    expect(find.text('Home'), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);
    await tester.tap(find.byTooltip('Close menu'));
    await tester.pumpAndSettle();
    expect(contentDx(tester), 48);
    expect(tester.getSize(find.byIcon(Icons.home)), const Size(20, 20));
  });

  testWidgets('§374 tablet/desktop rails and icons barely shrink', (
    tester,
  ) async {
    expect(RouterDrawerRail.widthForWidth(800), 72);
    expect(RouterDrawerRail.iconSizeForWidth(800), 24);
    expect(RouterDrawerRail.expandedIconSizeForWidth(800), 26);
    expect(RouterDrawerRail.widthForWidth(1200), 80);
    expect(RouterDrawerRail.iconSizeForWidth(1200), 26);
    expect(RouterDrawerRail.expandedIconSizeForWidth(1200), 28);
    await pumpMenu(tester, const Size(1200, 800));
    expect(contentDx(tester), 80);
    expect(tester.getSize(find.byIcon(Icons.home)), const Size(26, 26));
    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();
    expect(contentDx(tester), 304);
    expect(tester.getSize(find.byIcon(Icons.home)), const Size(28, 28));
    await tester.tap(find.byTooltip('Close menu'));
    await tester.pumpAndSettle();
    expect(contentDx(tester), 80);
    expect(tester.getSize(find.byIcon(Icons.home)), const Size(26, 26));
  });
}
