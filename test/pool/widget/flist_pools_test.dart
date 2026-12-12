import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  late Settings settings;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.getInstance();
  });

  testWidgets('F-List pools grid shows character pools (Nick)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FListPoolsPage(
            loader: (page, query, token) async => (
              pools: const [
                FListCharacterPool(name: 'Nick', bookmarked: true),
                FListCharacterPool(name: 'Stolas'),
              ],
              hasMore: false,
              warning: null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nick'), findsOneWidget);
    expect(find.text('Bookmarked character pool'), findsOneWidget);
    expect(find.text('Stolas'), findsOneWidget);
    expect(find.textContaining('has no pools'), findsNothing);
  });

  testWidgets('Nick pool page lists only Nick linked images', (tester) async {
    const FListCharacterPool nick = FListCharacterPool(
      name: 'Nick',
      characterId: '123',
      bookmarked: true,
    );
    // Cover and first image are the profile image, then
    // Nick's linked images.
    final List<Post> posts = fListCharacterPoolPostsWithProfile(
      fListGalleryPostsFromImages({
        'images': [
          {'image_id': '1', 'extension': 'jpg', 'name': 'Nick'},
          {'image_id': '2', 'extension': 'png', 'name': 'Nick'},
        ],
        'error': '',
      }),
      nick,
    );
    expect(posts.first.file, nick.avatar);
    expect(posts.first.preview, nick.cover);
    await tester.pumpWidget(
      MaterialApp(
        home: Provider<Settings>.value(
          value: settings,
          child: FListCharacterPoolPage(
            pool: nick,
            loader: (pool, token) async =>
                (pool: pool.copyWith(count: posts.length), posts: posts),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nick'), findsWidgets);
    expect(find.text('3 images · Open character'), findsOneWidget);
  });

  testWidgets('F-List pools keep loading more pages', (tester) async {
    final List<int> pages = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FListPoolsPage(
            loader: (page, query, token) async {
              pages.add(page);
              return switch (page) {
                1 => (
                  pools: const [
                    FListCharacterPool(name: 'Nick', bookmarked: true),
                    FListCharacterPool(name: 'Fat Doggy Dad'),
                  ],
                  hasMore: true,
                  warning: null,
                ),
                2 => (
                  pools: const [
                    // Duplicate of page 1 dedupes away.
                    FListCharacterPool(name: 'Fat Doggy Dad'),
                    FListCharacterPool(name: 'Greg Knight Dogman'),
                  ],
                  hasMore: true,
                  warning: null,
                ),
                _ => (
                  pools: [
                    for (int i = 0; i < 24; i++)
                      FListCharacterPool(name: 'Character $i'),
                  ],
                  hasMore: true,
                  warning: null,
                ),
              };
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // A short first page does not stop at a few pools: it
    // walks browser pages until the grid fills.
    expect(pages, [1, 2, 3]);
    expect(find.text('Nick'), findsOneWidget);
    expect(find.text('Fat Doggy Dad'), findsOneWidget);
  });
  testWidgets('F-List pools search asks the site, not just loaded pools', (
    tester,
  ) async {
    // Okami 2026-12-12: searching "legoshi" showed the
    // empty message because the field only filtered pools
    // already loaded (bookmarks + browser).
    final List<String> queries = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FListPoolsPage(
            loader: (page, query, token) async {
              queries.add(query);
              return (
                pools: query.isEmpty
                    ? const [FListCharacterPool(name: 'Nick', bookmarked: true)]
                    : const [
                        FListCharacterPool(name: 'Legoshi', characterId: '11'),
                      ],
                hasMore: false,
                warning: null,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nick'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'legoshi');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(queries, contains('legoshi'));
    expect(find.text('Legoshi'), findsOneWidget);
    expect(find.text('Nick'), findsNothing);
  });
}
