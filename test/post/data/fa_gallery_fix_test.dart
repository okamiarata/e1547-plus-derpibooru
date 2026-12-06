import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// FA gallery-fix tests (items (b), (c), (e)): cursor-based
/// pagination dedup, the hidden-WebView read fallback, and search
/// pagination dedup — all against a scripted Dio and the real FA
/// fixtures. No live reads are possible from this machine
/// (Cloudflare blocks every request from a datacenter IP), and the
/// WebView fallback itself can only be proven on a phone: here the
/// test pins that a challenged read degrades to the original
/// challenge when the helper cannot run, and that a non-challenge
/// read never takes the fallback path.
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

  /// A Dio whose every request is answered from [answer], recording
  /// the requested URLs. [answer] returns the HTML for a request,
  /// or null to reject it with a 404.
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

  group('feed pagination dedup (item b)', () {
    test('overlapping pages never repeat a submission', () async {
      final String feed = loadFixture('feed.html');
      final (Dio dio, _) = scriptedDio((options) {
        // Every page serves the same window: the worst possible
        // drift — the whole page is a duplicate of the previous one.
        if (options.uri.path.startsWith('/msg/submissions/')) return feed;
        return null;
      });
      addTearDown(dio.close);
      final PostClient client = postClient(dio);

      final List<Post> first = await client.furAffinityHomeFeed();
      expect(first, hasLength(72));
      final List<Post> second = await client.furAffinityHomeFeed(page: 2);
      // All 72 are already in the first page: deduped away.
      expect(second, isEmpty);
    });

    test('a refresh drops the stale next-page URL and seen ids', () async {
      final Map<String, String> answers = {
        'https://furaffinity.net/msg/submissions/new@72': loadFixture(
          'feed.html',
        ),
        'https://furaffinity.net/msg/submissions/new~58873864@72/': loadFixture(
          'feed-middlepage.html',
        ),
      };
      final (Dio dio, List<String> requested) = scriptedDio(
        (options) => answers[options.uri.toString()],
      );
      addTearDown(dio.close);
      final PostClient client = postClient(dio);

      final List<Post> first = await client.furAffinityHomeFeed();
      expect(first, hasLength(72));
      final List<Post> second = await client.furAffinityHomeFeed(page: 2);
      expect(second, hasLength(72));
      expect(
        second
            .map((post) => post.id)
            .toSet()
            .intersection(first.map((post) => post.id).toSet()),
        isEmpty,
      );

      // The feed moved on: the first URL now serves a new window.
      answers['https://furaffinity.net/msg/submissions/new@72'] = loadFixture(
        'feed-lastpage.html',
      );
      final List<Post> refreshed = await client.furAffinityHomeFeed();
      expect(refreshed, hasLength(10));
      expect(
        refreshed
            .map((post) => post.id)
            .toSet()
            .intersection(first.map((post) => post.id).toSet()),
        isEmpty,
      );
      // The old next-page URL was used once, in the first walk,
      // and never again after the refresh.
      expect(requested.where((url) => url.contains('new~58873864')).length, 1);
      // The refreshed window has no next link: past the end.
      final List<Post> pastEnd = await client.furAffinityHomeFeed(page: 2);
      expect(pastEnd, isEmpty);
    });
  });

  group('search pagination dedup (item e)', () {
    test('overlapping search pages never repeat a submission', () async {
      final String search = loadFixture('search.html');
      final (Dio dio, _) = scriptedDio((options) {
        if (options.uri.path == '/search/') return search;
        return null;
      });
      addTearDown(dio.close);
      final PostClient client = postClient(dio);

      final List<Post> first = await client.page(
        query: {'tags': 'dragon'},
        page: 1,
      );
      expect(first, hasLength(72));
      final List<Post> second = await client.page(
        query: {'tags': 'dragon'},
        page: 2,
      );
      expect(second, isEmpty);

      // A different query starts with a fresh seen set.
      final List<Post> other = await client.page(
        query: {'tags': 'fox'},
        page: 1,
      );
      expect(other, hasLength(72));

      // A refresh of the first query clears its seen ids.
      final List<Post> refreshed = await client.page(
        query: {'tags': 'dragon'},
        page: 1,
      );
      expect(refreshed, hasLength(72));
    });
  });

  group('challenged read fallback (item c)', () {
    test('a challenged read degrades to the original challenge when the '
        'website helper cannot run', () async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: 403,
                  data: loadFixture('challenge.html'),
                ),
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );
      addTearDown(dio.close);
      final PostClient client = postClient(dio);

      // No hidden WebView exists in a test: the fallback cannot
      // run, so the original challenge must surface unchanged —
      // the UI then offers Resolve as before.
      await expectLater(
        () => client.get(id: 49338772),
        throwsA(isA<FurAffinityChallengeException>()),
      );
    });

    test('a login-form read degrades to the signed-out error when the '
        'website helper cannot run', () async {
      final (Dio dio, List<String> requested) = scriptedDio((options) {
        if (options.uri.path == '/view/49338772') {
          return loadFixture('loggedout.html');
        }
        return null;
      });
      addTearDown(dio.close);
      final PostClient client = postClient(dio);

      // Dio signed out while the WebView may still hold the live
      // session: the read takes the fallback path, and with no
      // helper in a test the specific signed-out error surfaces.
      await expectLater(
        () => client.get(id: 49338772),
        throwsA(
          isA<FurAffinitySignedOutException>().having(
            (e) => e.message,
            'message',
            contains('session has expired'),
          ),
        ),
      );
      expect(requested, hasLength(1));
    });
  });
}
