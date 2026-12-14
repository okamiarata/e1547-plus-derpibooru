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
  testWidgets('§359 rail shows icons only and navigates', (tester) async {
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    bool? collapsed;
    setDrawerCollapsed = (value) => collapsed = value;
    drawerCollapsedSwitch.value = true;
    addTearDown(() {
      setDrawerCollapsed = null;
      drawerCollapsedSwitch.value = false;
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
          routes: {
            '/': (context) => Scaffold(
              drawer: const RouterDrawer(),
              body: Row(
                children: [
                  RouterDrawerRail(navigatorKey: navigatorKey),
                  const Expanded(child: Text('content')),
                ],
              ),
            ),
            '/wishlist': (context) =>
                const Scaffold(body: Text('wishlist page')),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Icons only: no destination names as text.
    expect(find.text('Home'), findsNothing);
    expect(find.text('Wishlist'), findsNothing);
    expect(find.byIcon(Icons.home), findsOneWidget);
    expect(find.byTooltip('Wishlist'), findsOneWidget);
    await tester.tap(find.byTooltip('Wishlist'));
    await tester.pumpAndSettle();
    expect(find.text('wishlist page'), findsOneWidget);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    // §360: hamburger on top of the rail opens the expanded
    // menu as overlay without leaving collapsed mode; the
    // mode switch lives only in that expanded form.
    expect(find.byIcon(Icons.menu), findsOneWidget);
    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();
    expect(find.text('Expand menu'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(collapsed, isNull);
    await tester.tap(find.text('Expand menu'));
    await tester.pumpAndSettle();
    expect(collapsed, isFalse);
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
    expect(RouterDrawerRail.widthForWidth(1200), 64);
    expect(RouterDrawerRail.iconSizeForWidth(1200), 24);
    expect(tester.getSize(find.byType(RouterDrawerRail)).width, 64);
    expect(tester.getTopLeft(find.byKey(const Key('rail-content'))).dx, 64);
  });
}
