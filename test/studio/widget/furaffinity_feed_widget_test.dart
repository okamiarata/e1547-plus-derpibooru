import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Widget tests for Part B: the FurAffinity feed in the Feeds
/// page (virtual-feed loader branch, merged-stream ordering by
/// submission id, like/+ on FA items) and the FurAffinity card in
/// the add-feed dialog (signed-out prompt + sign-in flow,
/// signed-in one-tap subscribe). Same harness as
/// `feed_recommendations_test.dart`.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late FeedRepository repository;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = FeedRepository(database: env.sqlite);
  });

  tearDownAll(() => env.dispose());

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

  const Identity faIdentity = Identity(
    id: 1,
    host: 'https://furaffinity.net',
    username: 'tester',
    headers: {'Cookie': 'a=1; b=2'},
  );

  PostClient postClient(Dio dio) => PostClient(
    dio: dio,
    pools: PoolClient(dio: dio, identity: faIdentity),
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
    identity: faIdentity,
  );

  /// One home-feed page as FA serves it (same shape as the data
  /// tests' fixture generator).
  String feedPage(
    List<({int id, String author, String title})> items, {
    int? nextSid,
  }) {
    final StringBuffer figures = StringBuffer();
    for (final item in items) {
      figures.writeln('''
<figure id="sid-${item.id}" class="r-general t-image">
<b><u><a href="/view/${item.id}/"><img src="//t.furaffinity.net/${item.id}@200-1738609746.jpg" data-width="400" data-height="300"></a></u></b>
<figcaption><p><a href="/view/${item.id}/">${item.title}</a></p><p><a href="/user/${item.author}/">${item.author}</a></p></figcaption>
</figure>''');
    }
    final String next = nextSid == null
        ? ''
        : '<a href="/msg/submissions/new~$nextSid@72">Next 72</a>';
    return '''
<html><body>
<a href="/user/tester/"><img class="loggedin_user_avatar" alt="Tester" src="//a.furaffinity.net/tester.gif"></a>
$figures$next</body></html>''';
  }

  /// A FurAffinity feed source answering from [pages] (URL ->
  /// home-feed HTML), with its cursors in the test database.
  FurAffinityFeedSource faSource(Map<String, String> pages) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final String? html = pages[options.uri.toString()];
          if (html == null) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: 404,
                  data: 'not found',
                ),
                type: DioExceptionType.badResponse,
              ),
            );
          } else {
            handler.resolve(
              Response(requestOptions: options, statusCode: 200, data: html),
            );
          }
        },
      ),
    );
    addTearDown(dio.close);
    return FurAffinityFeedSource(
      posts: postClient(dio),
      repository: FurAffinityFeedRepository(database: env.sqlite),
    );
  }

  /// A source whose refresh throws "not signed in" (a guest
  /// identity's client).
  FurAffinityFeedSource signedOutSource() {
    const Identity guest = Identity(
      id: 2,
      host: 'https://furaffinity.net',
      username: null,
      headers: {},
    );
    final Dio dio = Dio();
    addTearDown(dio.close);
    return FurAffinityFeedSource(
      posts: PostClient(
        dio: dio,
        pools: PoolClient(dio: dio, identity: guest),
        traits: ValueNotifier(
          const Traits(
            id: 2,
            userId: null,
            denylist: [],
            homeTags: '',
            avatar: null,
            perPage: null,
          ),
        ),
        identity: guest,
      ),
      repository: FurAffinityFeedRepository(database: env.sqlite),
    );
  }

  /// A source returning [items] in exactly this order, ignoring
  /// the home feed — the merged-stream ordering test needs
  /// scrambled FA items, and the real source always sorts them.
  FurAffinityFeedSource scrambledSource(List<FeedItem> items) {
    return _ScrambledFaSource(
      posts: postClient(Dio()),
      repository: FurAffinityFeedRepository(database: env.sqlite),
      items: items,
    );
  }

  /// An RSS feed with one dated item, for the ordering test.
  FeedClient rssClient() {
    const String rss = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"><channel><title>Test News</title>
<link>https://example.com</link>
<item><title>Dated news</title>
<link>https://example.com/dated</link>
<pubDate>Thu, 01 Jan 2026 00:00:00 GMT</pubDate>
<description>Old but dated.</description></item>
</channel></rss>''';
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response<String>(requestOptions: options, data: rss, statusCode: 200),
        ),
      ),
    );
    addTearDown(dio.close);
    return FeedClient(dio: dio);
  }

  /// A tall test surface so every stream card builds at once:
  /// the Feeds page is a ListView, and a 600px-tall viewport
  /// leaves the lower cards unbuilt (their titles never enter
  /// the tree, so an order assertion cannot see them).
  void setTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// The visible text widgets, in paint order — the stream order
  /// of the page under test.
  List<String> visibleTexts(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data ?? '')
      .where((text) => text.isNotEmpty)
      .toList();

  Future<void> resetFeeds() async {
    for (final FeedSubscription feed in await repository.all()) {
      await repository.delete(feed.id!);
    }
    await FurAffinityFeedRepository(database: env.sqlite).clear();
  }

  Future<void> openAddDialog(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Add a feed'));
    await tester.pumpAndSettle();
    expect(find.text('Recommended'), findsOneWidget);
    await tester.tap(find.text('FurAffinity Feeds'));
    await tester.pumpAndSettle();
  }

  /// The FurAffinity card inside the open dialog (the manage page
  /// behind it lists the subscribed feed under the same name).
  Finder faDialogCard() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.text('FurAffinity'),
  );

  testWidgets('the FA feed loads its items as cards, newest first', (
    tester,
  ) async {
    setTallSurface(tester);
    await resetFeeds();
    await repository.insert(furAffinityFeedSubscription());
    final FurAffinityFeedSource source = faSource({
      'https://furaffinity.net/msg/submissions/new@72': feedPage([
        (id: 105, author: 'alice', title: 'Alice 105'),
        (id: 104, author: 'alice', title: 'Alice 104'),
        (id: 103, author: 'alice', title: 'Alice 103'),
      ]),
    });
    await tester.pumpWidget(wrap(FeedsPage(furAffinityFeedSource: source)));
    await tester.pumpAndSettle();

    final List<String> texts = visibleTexts(tester);
    expect(texts.indexOf('Alice 105'), isNot(-1));
    expect(texts.indexOf('Alice 105') < texts.indexOf('Alice 104'), isTrue);
    expect(texts.indexOf('Alice 104') < texts.indexOf('Alice 103'), isTrue);
    // The card names the author and the feed.
    expect(find.text('by alice'), findsWidgets);
    expect(find.textContaining('FurAffinity'), findsWidgets);
  });

  testWidgets('FA items sort by thumb date below newer dated RSS items', (
    tester,
  ) async {
    setTallSurface(tester);
    await resetFeeds();
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/news.xml',
        title: 'Test News',
        category: FeedCategory.news,
      ),
    );
    await repository.insert(furAffinityFeedSubscription());
    // Scrambled on purpose: the merge must order them by id.
    final FurAffinityFeedSource source = scrambledSource([
      furAffinityPostToFeedItem(_faPost(id: 5, author: 'alice')),
      furAffinityPostToFeedItem(_faPost(id: 9, author: 'alice')),
      furAffinityPostToFeedItem(_faPost(id: 7, author: 'bob')),
    ]);
    await tester.pumpWidget(
      wrap(FeedsPage(client: rssClient(), furAffinityFeedSource: source)),
    );
    await tester.pumpAndSettle();

    final List<String> texts = visibleTexts(tester);
    // The dated RSS item (1 Jan 2026) first, then the FA items
    // by their thumbnail-encoded date (newest id newest here) —
    // never in source order.
    expect(texts.indexOf('Dated news'), isNot(-1));
    expect(texts.indexOf('Dated news') < texts.indexOf('FA 9'), isTrue);
    expect(texts.indexOf('FA 9') < texts.indexOf('FA 7'), isTrue);
    expect(texts.indexOf('FA 7') < texts.indexOf('FA 5'), isTrue);
  });

  testWidgets('a signed-out FA feed shows the sign-in error', (tester) async {
    await resetFeeds();
    await repository.insert(furAffinityFeedSubscription());
    await tester.pumpWidget(
      wrap(FeedsPage(furAffinityFeedSource: signedOutSource())),
    );
    await tester.pumpAndSettle();

    // The error card, not a silent empty stream.
    expect(find.text('Could not load FurAffinity'), findsOneWidget);
    expect(find.textContaining('signing in'), findsOneWidget);
    expect(find.text('No items yet'), findsNothing);
  });

  testWidgets('no FA identity shows the sign-in error, not silence', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(furAffinityFeedSubscription());
    // No injected source and no IdentityClient in the test tree:
    // the page cannot resolve a source, so it errors.
    await tester.pumpWidget(wrap(const FeedsPage()));
    await tester.pumpAndSettle();

    expect(find.text('Could not load FurAffinity'), findsOneWidget);
    expect(find.textContaining('Sign in to FurAffinity first'), findsOneWidget);
  });

  testWidgets('liking an FA item never reorders the stream', (tester) async {
    setTallSurface(tester);
    await resetFeeds();
    await repository.insert(furAffinityFeedSubscription());
    final FurAffinityFeedSource source = faSource({
      'https://furaffinity.net/msg/submissions/new@72': feedPage([
        (id: 105, author: 'alice', title: 'Alice 105'),
        (id: 104, author: 'alice', title: 'Alice 104'),
        (id: 103, author: 'alice', title: 'Alice 103'),
      ]),
    });
    await tester.pumpWidget(wrap(FeedsPage(furAffinityFeedSource: source)));
    await tester.pumpAndSettle();

    final List<String> before = visibleTexts(tester);
    expect(before.indexOf('Alice 105'), isNot(-1));

    await tester.tap(find.byTooltip('Add to favorites').first);
    await tester.pumpAndSettle();

    final List<String> after = visibleTexts(tester);
    expect(after.indexOf('Alice 105') < after.indexOf('Alice 104'), isTrue);
    expect(after.indexOf('Alice 104') < after.indexOf('Alice 103'), isTrue);
    final FeedMark? mark = await StudioRepository(
      database: env.sqlite,
    ).getFeedMark('https://www.furaffinity.net/view/105/');
    expect(mark?.favorite, isTrue);
  });

  testWidgets('the FA card shows the sign-in prompt when signed out', (
    tester,
  ) async {
    await resetFeeds();
    await tester.pumpWidget(
      wrap(const FeedsManagePage(furAffinitySignedIn: false)),
    );
    await tester.pumpAndSettle();

    await openAddDialog(tester);

    expect(find.text('FurAffinity'), findsOneWidget);
    expect(find.text('Sign in to FurAffinity first'), findsOneWidget);
  });

  testWidgets(
    'tapping the signed-out FA card opens sign-in, subscribes nothing',
    (tester) async {
      await resetFeeds();
      bool signInOpened = false;
      await tester.pumpWidget(
        wrap(
          FeedsManagePage(
            furAffinitySignedIn: false,
            onFurAffinitySignIn: (context) async {
              signInOpened = true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await openAddDialog(tester);
      await tester.tap(find.text('FurAffinity'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(signInOpened, isTrue);
      expect(await repository.hasUrl(furAffinityFeedUrl), isFalse);
      // The dialog stays open: the sign-in flow returns to it.
      expect(find.text('Recommended'), findsOneWidget);
    },
  );

  testWidgets('tapping the signed-in FA card subscribes the virtual feed', (
    tester,
  ) async {
    await resetFeeds();
    await tester.pumpWidget(
      wrap(const FeedsManagePage(furAffinitySignedIn: true)),
    );
    await tester.pumpAndSettle();

    await openAddDialog(tester);
    await tester.tap(faDialogCard());
    await tester.pumpAndSettle();
    // §432 choose content before adding.
    expect(find.text('Submissions'), findsOneWidget);
    expect(find.text('Journals'), findsOneWidget);
    expect(find.text('Both'), findsOneWidget);
    await tester.ensureVisible(find.text('Journals'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Journals'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(
      await repository.hasUrl(
        furAffinityFeedUrlFor(FurAffinityFeedContent.journals),
      ),
      isTrue,
    );
    final FeedSubscription subscribed = (await repository.all()).single;
    expect(subscribed.title, 'FurAffinity');
    expect(subscribed.category, FeedCategory.general);
    expect(find.text('Feed added'), findsOneWidget);
  });

  testWidgets('§432 re-adding FA updates content, no duplicate', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(furAffinityFeedSubscription());
    await tester.pumpWidget(
      wrap(const FeedsManagePage(furAffinitySignedIn: true)),
    );
    await tester.pumpAndSettle();

    await openAddDialog(tester);
    await tester.tap(faDialogCard());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submissions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submissions'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect((await repository.all()).length, 1);
    expect(
      (await repository.all()).single.url,
      furAffinityFeedUrlFor(FurAffinityFeedContent.submissions),
    );
  });
  testWidgets('§432 edit FA feed changes content choice', (tester) async {
    await resetFeeds();
    await repository.insert(furAffinityFeedSubscription());
    await tester.pumpWidget(
      wrap(const FeedsManagePage(furAffinitySignedIn: true)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit feed'));
    await tester.pumpAndSettle();
    expect(find.text('Both'), findsOneWidget);
    await tester.ensureVisible(find.text('Submissions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submissions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      (await repository.all()).single.url,
      furAffinityFeedUrlFor(FurAffinityFeedContent.submissions),
    );
  });
}

/// A minimal FurAffinity list post for the ordering test (only
/// the id, author and title matter to the conversion).
Post _faPost({required int id, required String author}) => Post(
  id: id,
  file: null,
  sample: 'https://t.furaffinity.net/$id@200-${1738609746 + id * 86400}.jpg',
  preview: 'https://t.furaffinity.net/$id@200-${1738609746 + id * 86400}.jpg',
  width: 400,
  height: 300,
  ext: 'jpg',
  size: 0,
  variants: null,
  tags: const {'general': []},
  uploaderId: 0,
  uploaderName: author,
  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: Rating.s,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: 'FA $id',
  sources: const [],
  pools: const [],
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: null,
    children: [],
  ),
);

/// A [FurAffinityFeedSource] returning [items] in exactly the
/// order given, so the merged-stream ordering can be tested
/// against scrambled input.
class _ScrambledFaSource extends FurAffinityFeedSource {
  _ScrambledFaSource({
    required super.posts,
    required super.repository,
    required this.items,
  });

  final List<FeedItem> items;

  @override
  Future<List<FeedItem>> refresh({
    FurAffinityFeedContent content = FurAffinityFeedContent.both,
  }) async => items;
}
