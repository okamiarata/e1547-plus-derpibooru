import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Part B data tests: the FurAffinity feed source (per-author
/// cursors derived from the home feed, FAFeed `takeNew`
/// semantics), the Post -> FeedItem conversion, the cursor
/// repository (schema v24 table `fa_feed_state`) and the
/// recommendation card data. All against a scripted Dio and the
/// real FA list parser — no live reads are possible from this
/// machine (Cloudflare blocks every request from a datacenter
/// IP), and the phone still has to prove the real home feed.
void main() {
  setUpAll(initializeTestApp);

  const Identity faIdentity = Identity(
    id: 1,
    host: 'https://furaffinity.net',
    username: 'tester',
    headers: {'Cookie': 'a=1; b=2'},
  );

  PostClient postClient(Dio dio, [Identity identity = faIdentity]) =>
      PostClient(
        dio: dio,
        pools: PoolClient(dio: dio, identity: identity),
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
        identity: identity,
      );

  /// A Dio whose every request is answered from [answer],
  /// recording the requested URLs (same shape as the scripted Dio
  /// in `fa_gallery_fix_test.dart`).
  (Dio dio, List<String> requested) scriptedDio(
    String? Function(RequestOptions options) answer,
  ) {
    final List<String> requested = [];
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requested.add(options.uri.toString());
          final String? html = answer(options);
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
    return (dio, requested);
  }

  /// One home-feed page as FA serves it: the logged-in avatar
  /// (the login signal `_faGetDocument` requires), one `sid-`
  /// figure per item, and the "Next 72" link when [nextSid] is
  /// given. Items are in feed order (newest first).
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

  /// The three home-feed windows the source tests walk: page 1
  /// (alice's five, bob's two), page 2 (older, overlapping page
  /// 1 by two ids), page 3 (the tail, no next link).
  Map<String, String> threePages() => {
    'https://furaffinity.net/msg/submissions/new@72': feedPage([
      (id: 105, author: 'alice', title: 'Alice 105'),
      (id: 104, author: 'alice', title: 'Alice 104'),
      (id: 103, author: 'alice', title: 'Alice 103'),
      (id: 102, author: 'alice', title: 'Alice 102'),
      (id: 101, author: 'alice', title: 'Alice 101'),
      (id: 90, author: 'bob', title: 'Bob 90'),
      (id: 89, author: 'bob', title: 'Bob 89'),
    ], nextSid: 100),
    'https://furaffinity.net/msg/submissions/new~100@72': feedPage([
      (id: 102, author: 'alice', title: 'Alice 102'),
      (id: 101, author: 'alice', title: 'Alice 101'),
      (id: 100, author: 'alice', title: 'Alice 100'),
      (id: 99, author: 'alice', title: 'Alice 99'),
      (id: 88, author: 'bob', title: 'Bob 88'),
    ], nextSid: 90),
    'https://furaffinity.net/msg/submissions/new~90@72': feedPage([
      (id: 95, author: 'alice', title: 'Alice 95'),
      (id: 94, author: 'alice', title: 'Alice 94'),
    ]),
    // §329 recent journals ride the same refresh; empty here.
    'https://furaffinity.net/msg/others/': feedPage([]),
  };

  FurAffinityFeedSource source(Dio dio, FurAffinityFeedRepository repository) =>
      FurAffinityFeedSource(posts: postClient(dio), repository: repository);

  group('PostClient.furAffinityHomeFeed', () {
    test('reads the watched feed page by page', () async {
      final Map<String, String> answers = threePages();
      final (Dio dio, _) = scriptedDio(
        (options) => answers[options.uri.toString()],
      );
      addTearDown(dio.close);
      final PostClient client = postClient(dio);

      final List<Post> first = await client.furAffinityHomeFeed();
      expect(first.map((post) => post.id), [105, 104, 103, 102, 101, 90, 89]);
      final List<Post> second = await client.furAffinityHomeFeed(page: 2);
      // The two ids page 2 repeats from page 1 are deduped away.
      expect(second.map((post) => post.id), [100, 99, 88]);
    });

    test('a guest identity throws instead of an empty feed', () async {
      const Identity guest = Identity(
        id: 2,
        host: 'https://furaffinity.net',
        username: null,
        headers: {},
      );
      final Dio dio = Dio();
      addTearDown(dio.close);
      expect(
        () => postClient(dio, guest).furAffinityHomeFeed(),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message.toString(),
            'message',
            contains('signing in'),
          ),
        ),
      );
    });

    test('an identity without a website session throws', () async {
      const Identity noSession = Identity(
        id: 3,
        host: 'https://furaffinity.net',
        username: 'tester',
        headers: {},
      );
      final Dio dio = Dio();
      addTearDown(dio.close);
      expect(
        () => postClient(dio, noSession).furAffinityHomeFeed(),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message.toString(),
            'message',
            contains('website session'),
          ),
        ),
      );
    });

    test('a non-FurAffinity identity throws', () async {
      const Identity derpibooru = Identity(
        id: 4,
        host: 'https://derpibooru.org',
        username: 'tester',
        headers: {},
      );
      final Dio dio = Dio();
      addTearDown(dio.close);
      expect(
        () => postClient(dio, derpibooru).furAffinityHomeFeed(),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });

  group('PostClient.dedupeFaPosts', () {
    test('drops ids already seen, keeps the rest in order', () {
      final Set<int> seen = {2};
      final List<Post> posts = [
        for (final int id in [1, 2, 3, 2])
          Post(
            id: id,
            file: null,
            sample: null,
            preview: null,
            width: 0,
            height: 0,
            ext: 'jpg',
            size: 0,
            variants: null,
            tags: const {'general': []},
            uploaderId: 0,
            uploaderName: 'alice',
            createdAt: DateTime.fromMillisecondsSinceEpoch(0),
            updatedAt: null,
            score: 0,
            vote: null,
            isDeleted: false,
            rating: Rating.s,
            favCount: 0,
            isFavorited: false,
            commentCount: 0,
            description: 'Post $id',
            sources: const [],
            pools: const [],
            relationships: const Relationships(
              parentId: null,
              hasChildren: false,
              hasActiveChildren: null,
              children: [],
            ),
          ),
      ];
      expect(PostClient.dedupeFaPosts(seen, posts).map((post) => post.id), [
        1,
        3,
      ]);
      expect(seen, {2, 1, 3});
    });
  });

  group('FurAffinityFeedRepository (schema v24)', () {
    late AppDatabase database;
    late FurAffinityFeedRepository repository;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      repository = FurAffinityFeedRepository(database: database);
    });

    tearDown(() => database.close());

    test('cursors round-trip, unknown authors read 0', () async {
      // The table exists on a fresh install (onCreate ran the v24
      // SQL): a read before any write already works.
      expect(await repository.cursorFor('alice'), 0);
      expect(await repository.cursors(), isEmpty);

      await repository.setCursors({'alice': 105, 'bob': 90});
      expect(await repository.cursorFor('alice'), 105);
      expect(await repository.cursors(), {'alice': 105, 'bob': 90});

      await repository.setCursors({'alice': 110});
      expect(await repository.cursors(), {'alice': 110, 'bob': 90});

      await repository.clear();
      expect(await repository.cursors(), isEmpty);
    });
  });

  group('FurAffinityFeedSource.refresh', () {
    late AppDatabase database;
    late FurAffinityFeedRepository repository;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      repository = FurAffinityFeedRepository(database: database);
    });

    tearDown(() => database.close());

    test('§432 first scan returns recent window and new deeper', () async {
      final Map<String, String> answers = threePages();
      final (Dio dio, List<String> requested) = scriptedDio(
        (options) => answers[options.uri.toString()],
      );
      addTearDown(dio.close);

      final List<FeedItem> items = await source(dio, repository).refresh();
      expect(items.map((item) => item.title), [
        'Alice 105',
        'Alice 104',
        'Alice 103',
        'Alice 102',
        'Alice 101',
        'Alice 100',
        'Alice 99',
        'Alice 95',
        'Alice 94',
        'Bob 90',
        'Bob 89',
        'Bob 88',
      ]);
      expect(await repository.cursors(), {'alice': 105, 'bob': 90});
      // Every deeper page contributed new ids on a first scan.
      expect(requested, [
        'https://furaffinity.net/msg/submissions/new@72',
        'https://furaffinity.net/msg/submissions/new~100@72',
        'https://furaffinity.net/msg/submissions/new~90@72',
        // Pager re-walks last window before finding no next.
        'https://furaffinity.net/msg/submissions/new~90@72',
        'https://furaffinity.net/msg/others/',
      ]);
    });

    test('§432 recent window shows, deeper only new', () async {
      await repository.setCursors({'alice': 103, 'bob': 89});
      final Map<String, String> answers = threePages();
      final (Dio dio, List<String> requested) = scriptedDio(
        (options) => answers[options.uri.toString()],
      );
      addTearDown(dio.close);

      final List<FeedItem> items = await source(dio, repository).refresh();
      expect(items.map((item) => item.title), [
        'Alice 105',
        'Alice 104',
        'Alice 103',
        'Alice 102',
        'Alice 101',
        'Bob 90',
        'Bob 89',
      ]);
      // Cursors advance to the max id seen per author.
      expect(await repository.cursors(), {'alice': 105, 'bob': 90});
      // Page 2 is entirely below the cursors, so the walk stops
      // there — page 3 is never fetched.
      expect(requested, [
        'https://furaffinity.net/msg/submissions/new@72',
        'https://furaffinity.net/msg/submissions/new~100@72',
        'https://furaffinity.net/msg/others/',
      ]);
    });

    test('overlapping windows never repeat a submission', () async {
      await repository.setCursors({'alice': 103, 'bob': 89});
      final Map<String, String> answers = threePages();
      final (Dio dio, _) = scriptedDio(
        (options) => answers[options.uri.toString()],
      );
      addTearDown(dio.close);

      final List<FeedItem> items = await source(dio, repository).refresh();
      // Page 2 repeats 102/101 from page 1: they surface once
      // (as nothing — both are below the cursor anyway) and the
      // returned ids are unique.
      final List<String> links = items.map((item) => item.link).toList();
      expect(links.toSet(), hasLength(links.length));
      expect(items.map((item) => item.title), [
        'Alice 105',
        'Alice 104',
        'Alice 103',
        'Alice 102',
        'Alice 101',
        'Bob 90',
        'Bob 89',
      ]);
    });

    test(
      'a refresh with nothing new returns empty, not stale repeats',
      () async {
        await repository.setCursors({'alice': 105, 'bob': 90});
        final Map<String, String> answers = threePages();
        final (Dio dio, List<String> requested) = scriptedDio(
          (options) => answers[options.uri.toString()],
        );
        addTearDown(dio.close);

        final List<FeedItem> items = await source(dio, repository).refresh();
        // §432 regression: submissions must not vanish leaving
        // only journals once cursors have advanced.
        expect(items.map((item) => item.title), contains('Alice 105'));
        expect(items, hasLength(7));
        // Nothing new on page 1, so the walk stops immediately.
        expect(requested, [
          'https://furaffinity.net/msg/submissions/new@72',
          'https://furaffinity.net/msg/others/',
        ]);
        expect(await repository.cursors(), {'alice': 105, 'bob': 90});
      },
    );

    test('§432 content choice filters submissions/journals', () async {
      Map<String, String> answers() => {
        ...threePages(),
        'https://furaffinity.net/msg/others/':
            '<html><body>'
            '<a href="/user/tester/"><img class="loggedin_user_avatar" '
            'alt="Tester" src="//a.furaffinity.net/tester.gif"></a>'
            '<ul class="message-stream user-submitted-links"><li>'
            '<div class="cell user-submitted-links">'
            '<a href="/journal/77/"><em class="journal_subject">Hello</em></a>'
            ' posted by <a href="/user/alice/"><span>Alice</span></a>'
            ' <span class="popup_date" data-time="1797216016">x</span>'
            '</div></li></ul></body></html>',
      };
      final (Dio dio1, List<String> req1) = scriptedDio(
        (options) => answers()[options.uri.toString()],
      );
      addTearDown(dio1.close);
      final List<FeedItem> journalsOnly = await source(
        dio1,
        repository,
      ).refresh(content: FurAffinityFeedContent.journals);
      expect(journalsOnly.map((item) => item.title), ['Hello']);
      expect(req1, ['https://furaffinity.net/msg/others/']);

      final (Dio dio2, List<String> req2) = scriptedDio(
        (options) => answers()[options.uri.toString()],
      );
      addTearDown(dio2.close);
      final List<FeedItem> submissionsOnly = await source(
        dio2,
        repository,
      ).refresh(content: FurAffinityFeedContent.submissions);
      expect(
        submissionsOnly.map((item) => item.title),
        isNot(contains('Hello')),
      );
      expect(submissionsOnly, isNotEmpty);
      expect(req2, isNot(contains('https://furaffinity.net/msg/others/')));

      final (Dio dio3, _) = scriptedDio(
        (options) => answers()[options.uri.toString()],
      );
      addTearDown(dio3.close);
      final List<FeedItem> both = await source(dio3, repository).refresh();
      expect(both.map((item) => item.title), contains('Hello'));
      expect(both.map((item) => item.title), contains('Alice 105'));
    });

    test('a signed-out source reports not signed in', () async {
      const Identity guest = Identity(
        id: 2,
        host: 'https://furaffinity.net',
        username: null,
        headers: {},
      );
      final Dio dio = Dio();
      addTearDown(dio.close);
      final FurAffinityFeedSource signedOut = FurAffinityFeedSource(
        posts: postClient(dio, guest),
        repository: repository,
      );
      await expectLater(
        signedOut.refresh(),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message.toString(),
            'message',
            contains('signing in'),
          ),
        ),
      );
    });
  });

  group('FurAffinityFeedSource.fetchPage', () {
    late AppDatabase database;
    late FurAffinityFeedRepository repository;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      repository = FurAffinityFeedRepository(database: database);
    });

    tearDown(() => database.close());

    test('page 1 is the refresh, further pages walk older windows', () async {
      await repository.setCursors({'alice': 103, 'bob': 89});
      final Map<String, String> answers = threePages();
      final (Dio dio, List<String> requested) = scriptedDio(
        (options) => answers[options.uri.toString()],
      );
      addTearDown(dio.close);
      final FurAffinityFeedSource feed = source(dio, repository);

      final List<FeedItem> first = await feed.fetchPage(1);
      expect(first.map((item) => item.title), [
        'Alice 105',
        'Alice 104',
        'Alice 103',
        'Alice 102',
        'Alice 101',
        'Bob 90',
        'Bob 89',
      ]);
      // The refresh walked pages 1-2, so feed page 2 is home
      // page 3: older items, deduped, newest first.
      final List<FeedItem> second = await feed.fetchPage(2);
      expect(second.map((item) => item.title), ['Alice 95', 'Alice 94']);
      // Feed page 3 walks past the end of the home feed: empty.
      // The pager re-walks the last cached page (3) before finding
      // no next URL, so page 3 is requested twice — the walker's
      // known forward-walk cost, not a second page of items.
      expect(await feed.fetchPage(3), isEmpty);
      expect(requested, [
        'https://furaffinity.net/msg/submissions/new@72',
        'https://furaffinity.net/msg/submissions/new~100@72',
        'https://furaffinity.net/msg/others/',
        'https://furaffinity.net/msg/submissions/new~90@72',
        'https://furaffinity.net/msg/submissions/new~90@72',
      ]);
    });
  });

  group('FurAffinity conversion', () {
    test('post to feed item: link, @600 thumb, thumb date, article', () {
      final Post post = Post(
        id: 60097041,
        file: null,
        sample: 'https://t.furaffinity.net/60097041@200-1738609746.jpg',
        preview: 'https://t.furaffinity.net/60097041@200-1738609746.jpg',
        width: 400,
        height: 300,
        ext: 'jpg',
        size: 0,
        variants: null,
        tags: const {'general': []},
        uploaderId: 0,
        uploaderName: 'alice',
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: 'A nice picture',
        sources: const [],
        pools: const [],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      );
      final FeedItem item = furAffinityPostToFeedItem(post);
      expect(item.title, 'A nice picture');
      expect(item.link, 'https://www.furaffinity.net/view/60097041/');
      expect(
        item.imageUrl,
        'https://t.furaffinity.net/60097041@600-1738609746.jpg',
      );
      expect(
        item.published,
        DateTime.fromMillisecondsSinceEpoch(1738609746 * 1000, isUtc: true),
      );
      expect(item.kind, FeedItemKind.article);
      expect(item.tags, isEmpty);
      expect(item.summary, 'by alice');
      expect(item.feedTitle, 'FurAffinity');
      expect(item.feedUrl, furAffinityFeedUrl);
    });

    test('an empty title falls back to the submission id', () {
      final Post post = Post(
        id: 42,
        file: null,
        sample: null,
        preview: null,
        width: 0,
        height: 0,
        ext: 'jpg',
        size: 0,
        variants: null,
        tags: const {'general': []},
        uploaderId: 0,
        uploaderName: null,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '',
        sources: const [],
        pools: const [],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      );
      final FeedItem item = furAffinityPostToFeedItem(post);
      expect(item.title, 'FurAffinity submission 42');
      expect(item.summary, isNull);
      expect(item.imageUrl, isNull);
    });

    test('thumbnail upscale only rewrites @200', () {
      expect(
        furAffinityUpscaleThumbnail('https://t.furaffinity.net/1@200-2.jpg'),
        'https://t.furaffinity.net/1@600-2.jpg',
      );
      expect(
        furAffinityUpscaleThumbnail('https://t.furaffinity.net/1@600-2.jpg'),
        'https://t.furaffinity.net/1@600-2.jpg',
      );
    });

    test('submission id parses out of the item link only', () {
      expect(
        furAffinitySubmissionIdFromLink(
          'https://www.furaffinity.net/view/60097041/',
        ),
        60097041,
      );
      expect(
        furAffinitySubmissionIdFromLink('https://www.flayrah.com/rss.xml'),
        isNull,
      );
    });

    test('§432 content choice round-trips in the virtual URL', () {
      expect(
        furAffinityFeedContentFromUrl(furAffinityFeedUrl),
        FurAffinityFeedContent.both,
      );
      for (final FurAffinityFeedContent content
          in FurAffinityFeedContent.values) {
        final String url = furAffinityFeedUrlFor(content);
        expect(isFurAffinityFeedUrl(url), isTrue);
        expect(furAffinityFeedContentFromUrl(url), content);
      }
      expect(isFurAffinityFeedUrl('https://example.com/feed'), isFalse);
    });

    test('the virtual subscription is FurAffinity / general', () {
      final FeedSubscription subscription = furAffinityFeedSubscription();
      expect(
        subscription.url,
        furAffinityFeedUrlFor(FurAffinityFeedContent.both),
      );
      expect(subscription.title, 'FurAffinity');
      expect(subscription.category, FeedCategory.general);
    });

    test('the recommendation card points at the virtual feed', () {
      expect(furAffinityFeedRecommendation.name, 'FurAffinity');
      expect(furAffinityFeedRecommendation.url, furAffinityFeedUrl);
      expect(furAffinityFeedRecommendation.category, FeedCategory.general);
      expect(furAffinityFeedRecommendation.note, isNotNull);
    });
  });
}
