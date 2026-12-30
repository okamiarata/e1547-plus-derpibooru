import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Dedicated FurAffinity fix (Okami, 2026-12-06): full detail
/// replaces the list partial, fav add/remove with WebView
/// fallback, Gallery home = global Recent Submissions while
/// watched stays in Timeline/feed, canonical /view/ URLs are
/// covered in post_page_url_test.
void main() {
  setUpAll(initializeTestApp);

  String loadFixture(String name) =>
      File('test/post/data/fixtures/fa/$name').readAsStringSync();

  const Identity faIdentity = Identity(
    id: 1,
    host: 'https://furaffinity.net',
    username: 'tester',
    headers: {'Cookie': 'a=1; b=2'},
  );

  PostClient postClient(
    Dio dio, {
    FurAffinityWebReadDocument? readDocument,
    FurAffinityWebToggleFavorite? toggleFavorite,
  }) => PostClient(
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
    furAffinityWebReadDocument: readDocument,
    furAffinityWebToggleFavorite: toggleFavorite,
  );

  String viewHtml({required bool favorited}) {
    String html = loadFixture('view.html');
    if (favorited) {
      html = html
          .replaceAll('/fav/49338772/', '/unfav/49338772/')
          .replaceAll('>+Fav<', '>-Fav<');
    }
    return html;
  }

  Dio scriptedDio(Future<Response> Function(RequestOptions options) respond) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            handler.resolve(await respond(options));
          } on DioException catch (e) {
            handler.reject(e);
          }
        },
      ),
    );
    return dio;
  }

  Response ok(RequestOptions options, String html) =>
      Response(requestOptions: options, statusCode: 200, data: html);

  group('full detail replaces the list partial', () {
    test('list figure is partial, submission fetch is full', () async {
      final Dio dio = scriptedDio((options) async {
        if (options.uri.path == '/search/') {
          return ok(options, loadFixture('search.html'));
        }
        return ok(options, viewHtml(favorited: false));
      });
      final PostClient client = postClient(dio);
      final List<Post> home = await client.page(
        page: 1,
        query: const {'tags': ''},
      );
      expect(home, isNotEmpty);
      expect(isFurAffinityPartialPost(home.first), isTrue);
      expect(home.first.file, isNull);
      expect(home.first.size, 0);
      expect(home.first.createdAt.millisecondsSinceEpoch, 0);

      final Post full = await client.get(id: 49338772);
      expect(isFurAffinityPartialPost(full), isFalse);
      expect(full.file, contains('d.furaffinity.net'));
      expect(full.sample, isNot(full.preview == null ? null : ''));
      expect(full.width, greaterThan(0));
      expect(full.height, greaterThan(0));
      expect(full.createdAt.millisecondsSinceEpoch, greaterThan(0));
      expect(full.size, greaterThan(0));
      expect(full.allTags, isNotEmpty);
    });

    test('detail query fetches over a fresh cached list partial', () async {
      final List<String> paths = [];
      final Dio dio = scriptedDio((options) async {
        paths.add(options.uri.path);
        return ok(options, viewHtml(favorited: false));
      });
      dio.queryCache = CachedQuery.asNewInstance();
      dio.queryIdentity = faIdentity.id;
      final PostClient client = postClient(dio);
      client.postCache.set(
        Post(
          id: 49338772,
          file: null,
          sample: 'https://t.furaffinity.net/thumb.jpg',
          preview: 'https://t.furaffinity.net/thumb.jpg',
          width: 400,
          height: 200,
          ext: 'jpg',
          size: 0,
          variants: null,
          tags: const {'general': []},
          uploaderId: 0,
          uploaderName: 'artist',
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
          updatedAt: null,
          score: 0,
          vote: null,
          isDeleted: false,
          rating: Rating.s,
          favCount: 0,
          isFavorited: false,
          commentCount: 0,
          description: 'partial',
          sources: const [],
          pools: const [],
          relationships: const Relationships(
            parentId: null,
            hasChildren: false,
            hasActiveChildren: null,
            children: [],
          ),
        ),
      );

      final Post? post = (await client.useGet(id: 49338772).fetch()).data;

      expect(paths, ['/view/49338772']);
      expect(post, isNotNull);
      expect(isFurAffinityPartialPost(post!), isFalse);
      expect(post.file, contains('d.furaffinity.net'));
    });

    test('cache merge never overwrites full with partial', () {
      final CachedQuery cache = CachedQuery.asNewInstance();
      final QueryBridge<Post, int> bridge = cache.bridge(
        const ['posts'],
        fromJson: Post.fromJson,
        merge: (existing, incoming) =>
            isFurAffinityPartialPost(incoming) &&
                !isFurAffinityPartialPost(existing)
            ? existing
            : incoming,
      );
      Post make({required bool partial}) => Post(
        id: 7,
        file: partial ? null : 'https://d.furaffinity.net/full.png',
        sample: 'https://t.furaffinity.net/thumb.jpg',
        preview: 'https://t.furaffinity.net/thumb.jpg',
        width: 400,
        height: 200,
        ext: 'png',
        size: partial ? 0 : 12345,
        variants: null,
        tags: const {'general': []},
        uploaderId: 0,
        uploaderName: 'artist',
        createdAt: partial
            ? DateTime.fromMillisecondsSinceEpoch(0)
            : DateTime.utc(2026, 12, 6),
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
      bridge.set(make(partial: true));
      bridge.set(make(partial: false));
      bridge.set(make(partial: true));
      expect(bridge.get(7)!.file, contains('full.png'));
      expect(bridge.get(7)!.size, 12345);
    });
  });

  group('favorite add/remove', () {
    test('add then remove through Dio', () async {
      bool favorited = false;
      final List<String> paths = [];
      final Dio dio = scriptedDio((options) async {
        paths.add(options.uri.path);
        if (options.uri.path.startsWith('/fav/')) favorited = true;
        if (options.uri.path.startsWith('/unfav/')) favorited = false;
        return ok(options, viewHtml(favorited: favorited));
      });
      final PostClient client = postClient(dio);
      await client.addFavorite(49338772);
      expect(favorited, isTrue);
      await client.removeFavorite(49338772);
      expect(favorited, isFalse);
      expect(paths.where((p) => p.startsWith('/fav/')), hasLength(1));
      expect(paths.where((p) => p.startsWith('/unfav/')), hasLength(1));
    });

    test('challenge on Dio falls back to WebView and confirms', () async {
      bool favorited = false;
      int webToggles = 0;
      final Dio dio = scriptedDio((options) async {
        if (options.uri.path.startsWith('/fav/')) {
          return ok(options, loadFixture('challenge.html'));
        }
        return ok(options, viewHtml(favorited: favorited));
      });
      final PostClient client = postClient(
        dio,
        toggleFavorite: ({required host, required favUrl}) async {
          webToggles++;
          expect(favUrl, contains('/fav/49338772/'));
          favorited = true;
        },
      );
      await client.addFavorite(49338772);
      expect(webToggles, 1);
      expect(favorited, isTrue);
    });

    test('signed-out Dio read falls back to WebView document', () async {
      final Dio dio = scriptedDio(
        (options) async => ok(options, loadFixture('loggedout.html')),
      );
      final PostClient client = postClient(
        dio,
        readDocument: ({required host, required url, seedCookies = const {}}) async {
          expect(url, contains('/view/49338772'));
          return viewHtml(favorited: true);
        },
      );
      final Post post = await client.get(id: 49338772);
      expect(post.isFavorited, isTrue);
      expect(isFurAffinityPartialPost(post), isFalse);
    });

    test('unchanged favorite surfaces a specific error', () async {
      final Dio dio = scriptedDio(
        (options) async => ok(options, viewHtml(favorited: false)),
      );
      final PostClient client = postClient(
        dio,
        toggleFavorite: ({required host, required favUrl}) async {},
      );
      expect(
        () => client.addFavorite(49338772),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('did not change'),
          ),
        ),
      );
    });
  });

  group('home recent vs watched', () {
    test('empty Gallery home is all-types search, watched is /msg/', () async {
      final List<Uri> requests = [];
      final Dio dio = scriptedDio((options) async {
        requests.add(options.uri);
        if (options.uri.path == '/search/') {
          return ok(options, loadFixture('search.html'));
        }
        return ok(options, loadFixture('feed.html'));
      });
      final PostClient client = postClient(dio);
      final List<Post> home = await client.page(
        page: 1,
        query: const {'tags': ''},
      );
      final List<Post> watched = await client.furAffinityHomeFeed();
      // /browse/ is one visual category only; the home search
      // sends every type checkbox so writing/music/flash/photo
      // appear alongside artwork.
      expect(requests.first.path, '/search/');
      expect(requests.first.queryParameters['page'], '1');
      expect(requests.first.queryParameters['q'], 'all');
      for (final String type in [
        'art',
        'music',
        'flash',
        'story',
        'photo',
        'poetry',
      ]) {
        expect(requests.first.queryParameters['type-$type'], '1');
      }
      expect(requests.first.queryParameters['rating-general'], '1');
      expect(requests.first.queryParameters['rating-mature'], '1');
      expect(requests.first.queryParameters['rating-adult'], '1');
      expect(requests.last.path, '/msg/submissions/new@72');
      expect(home.map((p) => p.ext), contains('txt'));
      expect(home.map((p) => p.id), isNot(watched.map((p) => p.id)));
    });

    test('home pagination dedupes overlapping pages', () async {
      final Dio dio = scriptedDio(
        (options) async => ok(options, loadFixture('search.html')),
      );
      final PostClient client = postClient(dio);
      final List<Post> first = await client.page(
        page: 1,
        query: const {'tags': ''},
      );
      final List<Post> second = await client.page(
        page: 2,
        query: const {'tags': ''},
      );
      expect(first, isNotEmpty);
      // Same fixture window served twice: page 2 adds nothing new.
      expect(second, isEmpty);
    });
  });
}
