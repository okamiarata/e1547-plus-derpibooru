import 'dart:async';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/widget/loading.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/post/widget/search/list.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:e1547/traits/traits.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §650: switching source keeps the current section.
/// The traits reload used to unmount the Navigator, whose
/// remount replayed the restored initial route
/// (Subscriptions) even when the user was on Home.
void main() {
  test('§650 section availability matrix per source', () {
    bool available(
      String path, {
      required String host,
      String? username = 'okamiarata',
      bool hideNsfw = false,
    }) => gallerySectionAvailableForSource(
      path,
      host: host,
      username: username,
      hideNsfw: hideNsfw,
    );

    // Home/New/Subscriptions and mode sections always stay.
    for (final String path in [
      '/',
      '/hot',
      '/search',
      '/subscriptions',
      '/bookmarks',
      '/pools',
      '/gallery/new-submissions',
      '/timeline',
      '/commissions',
      '/stories',
      '/feeds',
      '/multimedia/music',
      '/settings',
    ]) {
      expect(available(path, host: 'e621.net'), isTrue, reason: path);
      expect(
        available(path, host: 'furaffinity.net', username: null),
        isTrue,
        reason: path,
      );
    }

    // Follows/Post Updates: artist-profile sources only.
    expect(available('/follows', host: 'furaffinity.net'), isTrue);
    expect(available('/newest-followed', host: 'furaffinity.net'), isTrue);
    expect(available('/comic-updates', host: 'furaffinity.net'), isTrue);
    expect(available('/follows', host: 'e621.net'), isFalse);
    expect(available('/newest-followed', host: 'derpibooru.org'), isFalse);
    expect(
      available('/follows', host: 'furaffinity.net', username: null),
      isFalse,
    );

    // Profile/Favourites need a signed-in account.
    expect(available('/profile', host: 'e621.net'), isTrue);
    expect(available('/favorites', host: 'e621.net'), isTrue);
    expect(available('/profile', host: 'e621.net', username: null), isFalse);
    expect(available('/favorites', host: 'e621.net', username: ''), isFalse);

    // Pixiv-only sections.
    expect(available('/newest-by-users', host: 'pixiv.net'), isTrue);
    expect(available('/newest-by-users', host: 'e621.net'), isFalse);
    expect(available('/r18-new', host: 'https://www.pixiv.net/r18'), isTrue);
    expect(
      available('/r18-new', host: 'https://www.pixiv.net/r18', hideNsfw: true),
      isFalse,
    );
    expect(available('/r18-rankings', host: 'pixiv.net'), isFalse);

    // Yerf-only Artists.
    expect(available('/yerf/artists', host: 'yerf.metafur.org'), isTrue);
    expect(available('/yerf/artists', host: 'e621.net'), isFalse);
  });

  testWidgets('§650 traits reload keeps Navigator section, not initial route', (
    tester,
  ) async {
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    Future<void> future = Future<void>.value();
    late StateSetter setOuter;

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        // Restored at app start: Subscriptions.
        initialRoute: '/subscriptions',
        routes: {
          '/': (_) => const Scaffold(body: Text('Home section')),
          '/subscriptions': (_) =>
              const Scaffold(body: Text('Subscriptions section')),
        },
        builder: (context, child) => LoadingShell(
          child: StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return LoadingLayer<void>(
                future: future,
                builder: (context, _) => child!,
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Subscriptions section'), findsOneWidget);

    // User moves to Home, then switches source: the
    // traits future is replaced by a pending one.
    navigatorKey.currentState!.pushNamedAndRemoveUntil('/', (_) => false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Home section'), findsOneWidget);

    final Completer<void> reload = Completer<void>();
    setOuter(() {
      future = reload.future;
    });
    await tester.pump();
    // Still Home while reloading — no blank unmount,
    // no replay of the restored Subscriptions route.
    expect(find.text('Home section'), findsOneWidget);
    expect(find.text('Subscriptions section'), findsNothing);

    reload.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Home section'), findsOneWidget);
    expect(find.text('Subscriptions section'), findsNothing);
  });

  testWidgets('§650 observer tracks the current section per Navigator', (
    tester,
  ) async {
    final AnyRouteObserver observer = AnyRouteObserver();
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [observer],
        initialRoute: '/',
        routes: {
          '/': (_) => const Scaffold(body: Text('home')),
          '/follows': (_) => const Scaffold(body: Text('follows')),
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(observer.currentSection({'/', '/follows'}), '/');
    navigatorKey.currentState!.pushNamed('/follows');
    await tester.pumpAndSettle();
    expect(observer.currentSection({'/', '/follows'}), '/follows');
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(observer.currentSection({'/', '/follows'}), '/');
  });

  testWidgets('§650 clean switch hides strip/bubbles, off restores', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      MaterialApp(
        home: Provider<Settings>.value(
          value: settings,
          child: Scaffold(
            body: Column(
              children: [
                DrawerDenySwitchBody(
                  denying: true,
                  blockedCount: 0,
                  entryCounts: const {},
                  allowedList: const [],
                  updateDenying: (_) {},
                  updateAllowedList: (_) {},
                ),
                const Expanded(
                  child: ElementTile(
                    cover: ColoredBox(color: Colors.blue),
                    title: 'Clean title',
                    subtitle: 'artist name',
                    sectionIcon: Icons.image,
                    onMenu: _noop,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Blacklist'), findsOneWidget);
    expect(find.text('Clean post images'), findsOneWidget);
    expect(find.text('Clean title'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    expect(find.byIcon(Icons.image), findsOneWidget);

    await tester.tap(find.text('Clean post images'));
    await tester.pump();
    expect(settings.cleanPostTiles.value, isTrue);
    expect(find.text('Clean title'), findsNothing);
    expect(find.text('artist name'), findsNothing);
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.byIcon(Icons.image), findsNothing);

    await tester.tap(find.text('Clean post images'));
    await tester.pump();
    expect(settings.cleanPostTiles.value, isFalse);
    expect(find.text('Clean title'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
  });

  test('§650 locally filtered page keeps fetching, no false end', () {
    // blep Video score:>20: 4 visible, raw pages remain.
    expect(
      shouldAutoFetchNextPostPage(
        visibleCount: 4,
        lastPageVisibleCount: 4,
        hasNextPage: true,
        isLoading: false,
        hasError: false,
      ),
      isTrue,
    );
    // Blacklist emptied the last raw page entirely.
    expect(
      shouldAutoFetchNextPostPage(
        visibleCount: 40,
        lastPageVisibleCount: 0,
        hasNextPage: true,
        isLoading: false,
        hasError: false,
      ),
      isTrue,
    );
    // Raw end, loading and error stop the auto-fetch.
    for (final (bool, bool, bool) state in [
      (false, false, false),
      (true, true, false),
      (true, false, true),
    ]) {
      expect(
        shouldAutoFetchNextPostPage(
          visibleCount: 4,
          lastPageVisibleCount: 0,
          hasNextPage: state.$1,
          isLoading: state.$2,
          hasError: state.$3,
        ),
        isFalse,
      );
    }
    // Enough visible: normal scroll paging takes over.
    expect(
      shouldAutoFetchNextPostPage(
        visibleCount: 40,
        lastPageVisibleCount: 12,
        hasNextPage: true,
        isLoading: false,
        hasError: false,
      ),
      isFalse,
    );
  });

  test('§650 shared like state is per post + exact account', () {
    final PostFavoriteState state = PostFavoriteState.instance;
    state.set(
      host: 'https://blep.art',
      username: 'OkamiArata',
      postId: 650001,
      liked: true,
    );
    expect(
      state.liked(host: 'blep.art', username: 'okamiarata', postId: 650001),
      isTrue,
    );
    expect(
      state.liked(host: 'blep.art', username: 'other', postId: 650001),
      isNull,
    );
    expect(
      state.liked(host: 'e621.net', username: 'okamiarata', postId: 650001),
      isNull,
    );
    state.set(
      host: 'blep.art',
      username: 'okamiarata',
      postId: 650001,
      liked: false,
    );
    expect(
      state.liked(host: 'blep.art', username: 'okamiarata', postId: 650001),
      isFalse,
    );
  });

  testWidgets('§650 Fiction character tile like persists', (tester) async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final CharacterRepository repository = CharacterRepository(database: db);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 240,
            child: CharacterPostTile(
              character: StudioCharacter(id: 7, name: 'Liked OC'),
              repository: repository,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    final FeedMark? mark = await StudioRepository(
      database: db,
    ).getFeedMark(characterMarkKey(7));
    expect(mark?.favorite, isTrue);
    await tester.tap(find.byIcon(Icons.favorite));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });
}

void _noop() {}
