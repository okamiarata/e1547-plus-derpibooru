import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// FurAffinity client-layer tests: the read layer against a scripted
/// Dio (no live reads are possible from this machine — Cloudflare
/// blocks every request from a datacenter IP), and the Dio
/// interceptors Ceylo's transports imply (browser headers,
/// `Set-Cookie` folding). Parser-only coverage lives in
/// `furaffinity_test.dart`.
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
    furAffinityWebToggleFavorite: toggleFavorite,
  );

  Dio rejectingDio({
    required int statusCode,
    required Object? data,
    String path = '/view/49338772',
  }) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == path) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: statusCode,
                  data: data,
                ),
                type: DioExceptionType.badResponse,
              ),
            );
          } else {
            handler.next(options);
          }
        },
      ),
    );
    return dio;
  }

  group('400 with a body', () {
    test('a 400 submission page is parsed like a 200', () async {
      final Dio dio = rejectingDio(
        statusCode: 400,
        data: loadFixture('view.html'),
      );
      final Post post = await postClient(dio).get(id: 49338772);
      expect(post.id, 49338772);
      expect(
        post.file,
        'https://d.furaffinity.net/art/annetpeas/1665402309/'
        '1665402309.annetpeas_the_hookah_fa.png',
      );
    });

    test('a 400 fav-toggle page is parsed instead of thrown', () async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.path == '/view/49338772') {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: loadFixture('view.html'),
                ),
              );
            } else if (options.uri.path.startsWith('/fav/49338772/')) {
              // The fixture page still shows the submission unfaved,
              // so the toggle reports "did not change" — the point
              // is the 400 body was parsed, not thrown as a Dio error.
              handler.reject(
                DioException(
                  requestOptions: options,
                  response: Response(
                    requestOptions: options,
                    statusCode: 400,
                    data: loadFixture('view.html'),
                  ),
                  type: DioExceptionType.badResponse,
                ),
              );
            } else {
              handler.next(options);
            }
          },
        ),
      );
      final PostClient client = postClient(
        dio,
        // The WebView fallback also leaves it unfaved, so the
        // confirmed final state reports "did not change".
        toggleFavorite: ({required host, required favUrl}) async {},
      );
      await client.get(id: 49338772);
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

    test('a 400 with an empty body still throws', () async {
      final Dio dio = rejectingDio(statusCode: 400, data: '');
      expect(
        () => postClient(dio).get(id: 49338772),
        throwsA(isA<DioException>()),
      );
    });

    test('a 500 still throws', () async {
      final Dio dio = rejectingDio(statusCode: 500, data: 'error');
      expect(
        () => postClient(dio).get(id: 49338772),
        throwsA(isA<DioException>()),
      );
    });
  });

  group('challenge responses', () {
    test('a challenge page served as 200 throws the typed error', () async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: loadFixture('challenge.html'),
            ),
          ),
        ),
      );
      expect(
        () => postClient(dio).get(id: 49338772),
        throwsA(isA<FurAffinityChallengeException>()),
      );
    });

    test(
      'a plain 403 without challenge markers throws the typed error',
      () async {
        final Dio dio = rejectingDio(statusCode: 403, data: 'Forbidden');
        expect(
          () => postClient(dio).get(id: 49338772),
          throwsA(isA<FurAffinityChallengeException>()),
        );
      },
    );

    test('a 403 with the challenge header throws the typed error', () async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException(
              requestOptions: options,
              response: Response(
                requestOptions: options,
                statusCode: 403,
                headers: Headers.fromMap({
                  'cf-mitigated': ['challenge'],
                }),
                data: loadFixture('challenge.html'),
              ),
              type: DioExceptionType.badResponse,
            ),
          ),
        ),
      );
      expect(
        () => postClient(dio).get(id: 49338772),
        throwsA(isA<FurAffinityChallengeException>()),
      );
    });

    test(
      'a 500 still throws a plain DioException, not the typed error',
      () async {
        final Dio dio = rejectingDio(statusCode: 500, data: 'error');
        expect(
          () => postClient(dio).get(id: 49338772),
          throwsA(
            isA<DioException>().having(
              (e) => e,
              'not the challenge error',
              isNot(isA<FurAffinityChallengeException>()),
            ),
          ),
        );
      },
    );
  });

  group('disabled user page', () {
    test('a System Message page throws the site message, not a user', () async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: loadFixture('user-disabled.html'),
            ),
          ),
        ),
      );
      final UserClient client = UserClient(dio: dio, identity: faIdentity);
      expect(
        () => client.getByName(name: 'misakiquin'),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('Access has been disabled'),
          ),
        ),
      );
    });
  });

  group('FurAffinity Dio interceptors', () {
    late List<String> requestedPaths;
    late Map<String, dynamic> seenHeaders;
    late Map<String, String>? persistedHeaders;

    Dio faDio({required Map<String, String> headers}) {
      requestedPaths = [];
      seenHeaders = {};
      persistedHeaders = null;
      final Dio dio = createDefaultDio(
        Identity(
          id: 1,
          host: 'https://furaffinity.net',
          username: 'tester',
          headers: headers,
        ),
        onHeadersChanged: (headers) => persistedHeaders = headers,
      );
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requestedPaths.add(options.path);
            seenHeaders = Map.of(options.headers);
            // resolve(..., true): run the following response
            // interceptors, like a real adapter response does — a
            // plain resolve() skips them (Dio 5.9.2).
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                // A signed-in page: the fold only persists a
                // rotation from a response that proves a session
                // (see the signed-in proof in the Dio fold).
                data: loadFixture('loggedin.html'),
                headers: Headers.fromMap({
                  'set-cookie': [
                    'b=new-b; Path=/; Domain=.furaffinity.net',
                    'cf_clearance=new-clearance; Path=/',
                    '__cf_bm=new-bm; Path=/',
                  ],
                }),
              ),
              true,
            );
          },
        ),
      );
      return dio;
    }

    test('page requests carry browser navigation headers', () async {
      final Dio dio = faDio(headers: {'Cookie': 'a=1; b=2; cf_clearance=old'});
      await dio.get(
        '/view/1',
        options: Options(responseType: ResponseType.plain),
      );
      expect(seenHeaders['Accept'], startsWith('text/html'));
      expect(seenHeaders['Accept-Language'], 'en-US,en;q=0.9');
      expect(seenHeaders['sec-fetch-dest'], 'document');
      expect(seenHeaders['sec-fetch-mode'], 'navigate');
      expect(seenHeaders['sec-fetch-site'], 'none');
      expect(seenHeaders['sec-fetch-user'], '?1');
      expect(seenHeaders['Upgrade-Insecure-Requests'], '1');
    });

    test('Set-Cookie rotation is folded and persisted', () async {
      final Dio dio = faDio(headers: {'Cookie': 'a=1; b=2; cf_clearance=old'});
      await dio.get(
        '/view/1',
        options: Options(responseType: ResponseType.plain),
      );
      final String cookie =
          dio.options.headers[HttpHeaders.cookieHeader] as String;
      expect(cookie, contains('a=1'));
      expect(cookie, contains('b=new-b'));
      expect(cookie, contains('cf_clearance=new-clearance'));
      expect(cookie, contains('__cf_bm=new-bm'));
      // The session/clearance changed, so the new header is persisted.
      expect(persistedHeaders?[HttpHeaders.cookieHeader], cookie);
    });

    test('a __cf_bm-only rotation is folded, not persisted', () async {
      final Dio dio = createDefaultDio(
        const Identity(
          id: 1,
          host: 'https://furaffinity.net',
          username: 'tester',
          headers: {'Cookie': 'a=1; b=2; __cf_bm=old-bm'},
        ),
        onHeadersChanged: (headers) => persistedHeaders = headers,
      );
      persistedHeaders = null;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: '',
              headers: Headers.fromMap({
                'set-cookie': ['__cf_bm=new-bm; Path=/'],
              }),
            ),
            true,
          ),
        ),
      );
      await dio.get(
        '/view/1',
        options: Options(responseType: ResponseType.plain),
      );
      final String cookie =
          dio.options.headers[HttpHeaders.cookieHeader] as String;
      expect(cookie, contains('__cf_bm=new-bm'));
      // In memory only: persisting a constantly-rotating cookie
      // would rebuild the whole client on every page.
      expect(persistedHeaders, isNull);
    });

    test('no stored session means no folding', () async {
      final Dio dio = faDio(headers: const {});
      await dio.get(
        '/view/1',
        options: Options(responseType: ResponseType.plain),
      );
      expect(dio.options.headers[HttpHeaders.cookieHeader], isNull);
      expect(persistedHeaders, isNull);
    });

    test(
      'a 403 response folds its Set-Cookie in memory only (error path)',
      () async {
        final Dio dio = createDefaultDio(
          const Identity(
            id: 1,
            host: 'https://furaffinity.net',
            username: 'tester',
            headers: {'Cookie': 'a=1; b=2; cf_clearance=old'},
          ),
          onHeadersChanged: (headers) => persistedHeaders = headers,
        );
        persistedHeaders = null;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.reject(
              DioException(
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: 403,
                  data: '',
                  headers: Headers.fromMap({
                    'set-cookie': ['cf_clearance=fresh; Path=/'],
                  }),
                ),
                type: DioExceptionType.badResponse,
              ),
              // Like resolve(..., true) above: run the following error
              // interceptors, like a real adapter response does — a
              // plain reject() skips them.
              true,
            ),
          ),
        );
        await expectLater(
          () => dio.get(
            '/view/1',
            options: Options(responseType: ResponseType.plain),
          ),
          throwsA(isA<DioException>()),
        );
        // The error path folds too: the next request carries the
        // fresh clearance instead of the refused one — in memory
        // only. A 403 carries no signed-in page, so the rotation is
        // never persisted (the fold's signed-in proof).
        final String cookie =
            dio.options.headers[HttpHeaders.cookieHeader] as String;
        expect(cookie, contains('cf_clearance=fresh'));
        expect(persistedHeaders, isNull);
      },
    );
  });

  group('home and chips without keyword (Browse)', () {
    const String emptySearch = '''
<html><body>
<div class="mobile-navigation"><div class="aligncenter"><h2><a href="/user/tester/">Tester</a></h2></div></div>
<div id="search-results"><section id="gallery-search-results"></section></div>
</body></html>''';

    String searchPage(List<int> ids, {String typeClass = 't-image'}) {
      final String figures = ids
          .map(
            (id) =>
                '<figure id="sid-$id" class="r-general $typeClass">'
                '<b><u><a href="/view/$id/">'
                '<img src="https://t.furaffinity.net/$id.jpg" '
                'data-width="400" data-height="300"></a></u></b>'
                '<figcaption><p><a href="/view/$id/">Post $id</a></p>'
                '<p><a href="/user/tester/">Tester</a></p></figcaption>'
                '</figure>',
          )
          .join();
      return '<html><body>'
          '<div class="mobile-navigation"><div class="aligncenter">'
          '<h2><a href="/user/tester/">Tester</a></h2></div></div>'
          '<div id="search-results">'
          '<section id="gallery-search-results">$figures</section>'
          '</div></body></html>';
    }

    Dio scriptedSearchDio(
      List<Map<String, dynamic>> requests,
      String Function(Map<String, dynamic> params) answer,
    ) {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final Map<String, dynamic> params = Map.of(options.queryParameters);
            params['_path'] = options.uri.path;
            requests.add(params);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: answer(params),
              ),
            );
          },
        ),
      );
      return dio;
    }

    test('Home without keyword reads Browse recent in one fetch', () async {
      // The dragon HARs only cover keyword search: without a
      // keyword q=* comes back empty and the empty-q fallback
      // is recent uploads ignoring the type checkboxes, so
      // every chip showed the same grid (phone 2026-12-11).
      // Operator-free feeds read Browse instead: one direct
      // fetch, no Next-form walk, so the grid fills at once.
      final List<Map<String, dynamic>> requests = [];
      final List<Post> posts = await postClient(
        scriptedSearchDio(requests, (params) => searchPage([1, 2])),
      ).page(page: 1, query: const {'tags': ''});
      expect(posts.map((post) => post.id), [1, 2]);
      expect(requests.length, 1);
      expect(requests.single['_path'], '/browse/');
      expect(requests.single['cat'], '0');
      expect(requests.single['atype'], '0');
      expect(requests.single['species'], '0');
      expect(requests.single.containsKey('q'), isFalse);
      expect(requests.single['page'], '1');
      expect(requests.single['per_page'], '72');
      expect(requests.single['rating_general'], '1');
      expect(requests.single['rating_adult'], '1');
    });

    test('home still empty throws instead of false No posts', () async {
      final List<Map<String, dynamic>> requests = [];
      await expectLater(
        postClient(
          scriptedSearchDio(requests, (params) => emptySearch),
        ).page(page: 1, query: const {'tags': ''}),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('no readable submissions'),
          ),
        ),
      );
      expect(requests.length, 1);
      expect(requests.single['_path'], '/browse/');
    });

    test('Home paginates Browse with direct target pages', () async {
      final List<Map<String, dynamic>> requests = [];
      final PostClient client = postClient(
        scriptedSearchDio(requests, (params) {
          return switch (params['page']) {
            '2' => searchPage([3, 4]),
            '3' => searchPage([5]),
            _ => searchPage([1, 2]),
          };
        }),
      );

      expect(
        (await client.page(
          page: 1,
          query: const {'tags': ''},
        )).map((post) => post.id),
        [1, 2],
      );
      expect(
        (await client.page(
          page: 2,
          query: const {'tags': ''},
        )).map((post) => post.id),
        [3, 4],
      );
      expect(
        (await client.page(
          page: 3,
          query: const {'tags': ''},
        )).map((post) => post.id),
        [5],
      );
      expect(
        requests.map(
          (params) => (
            params['_path'],
            params['page'],
            params['next_page'],
            params['q'],
          ),
        ),
        [
          ('/browse/', '1', null, null),
          ('/browse/', '2', null, null),
          ('/browse/', '3', null, null),
        ],
      );
      expect(requests.every((params) => params['per_page'] == '72'), isTrue);
    });

    test('empty-q fallback owns later Hot pages', () async {
      // Hot stays on the search route (Browse has no
      // popularity sort); its untyped wildcard may still fall
      // back to the recent-uploads page, which then owns the
      // rest of the walk with Next-form pagination.
      final List<Map<String, dynamic>> requests = [];
      final PostClient client = postClient(
        scriptedSearchDio(requests, (params) {
          if (params['q'] == '*') return emptySearch;
          return params['next_page'] == 'Next'
              ? searchPage([3])
              : searchPage([1, 2]);
        }),
      );

      expect(
        (await client.page(
          page: 1,
          query: const {'tags': 'order:rank'},
        )).map((post) => post.id),
        [1, 2],
      );
      expect(
        (await client.page(
          page: 2,
          query: const {'tags': 'order:rank'},
        )).map((post) => post.id),
        [3],
      );
      // No second q=* probe on page 2: the fallback result set
      // continues with the Next-form contract.
      expect(
        requests.map(
          (params) => (params['q'], params['page'], params['next_page']),
        ),
        [('*', '1', null), ('', '1', null), ('', '1', 'Next')],
      );
    });

    test('keyword search keeps direct target-page pagination', () async {
      final List<Map<String, dynamic>> requests = [];
      final PostClient client = postClient(
        scriptedSearchDio(
          requests,
          (params) => searchPage([int.parse(params['page'] as String)]),
        ),
      );

      await client.page(page: 1, query: const {'tags': 'dragon'});
      await client.page(page: 2, query: const {'tags': 'dragon'});
      expect(
        requests.map(
          (params) => (params['q'], params['page'], params['next_page']),
        ),
        [('@keywords dragon', '1', null), ('@keywords dragon', '2', null)],
      );
    });

    test('a duplicated raw page does not end the home feed', () async {
      final List<Map<String, dynamic>> requests = [];
      final PostClient client = postClient(
        scriptedSearchDio(requests, (params) {
          if (params['page'] == '3') return searchPage([3]);
          // Browse pages 1 and 2 repeat the same ids (new
          // uploads shifted the window between fetches).
          return searchPage([1, 2]);
        }),
      );

      await client.page(page: 1, query: const {'tags': ''});
      expect(
        (await client.page(
          page: 2,
          query: const {'tags': ''},
        )).map((post) => post.id),
        [3],
      );
      expect(requests.map((params) => (params['_path'], params['page'])), [
        ('/browse/', '1'),
        ('/browse/', '2'),
        ('/browse/', '3'),
      ]);
    });

    test('Hot stays on search with popularity sort and Next pages', () async {
      final List<Map<String, dynamic>> requests = [];
      final PostClient client = postClient(
        scriptedSearchDio(requests, (params) {
          if (params['next_page'] == 'Next' && params['page'] == '1') {
            return searchPage([3, 4]);
          }
          return searchPage([1, 2]);
        }),
      );

      expect(
        (await client.page(
          page: 1,
          query: const {'tags': 'order:rank'},
        )).map((post) => post.id),
        [1, 2],
      );
      expect(
        (await client.page(
          page: 2,
          query: const {'tags': 'order:rank'},
        )).map((post) => post.id),
        [3, 4],
      );
      expect(
        requests.map(
          (params) => (
            params['q'],
            params['order-by'],
            params['page'],
            params['next_page'],
          ),
        ),
        [('*', 'popularity', '1', null), ('*', 'popularity', '1', 'Next')],
      );
    });

    test('Hot by category reads Browse cats, All stays search', () async {
      // Phone 2026-12-11: Hot only loaded All; typed Hot was
      // q=* (empty) with no fallback. Typed Hot reads the
      // Browse categories like the Home chips.
      for (final (String tags, List<String> cats) in [
        ('order:rank type:video', ['37', '38', '39']),
        ('order:rank type:music', ['16', '17']),
        ('order:rank type:reading', ['13', '14', '15']),
        ('order:rank type:web', ['7', '40']),
        ('order:rank type:image', ['0']),
      ]) {
        final List<Map<String, dynamic>> requests = [];
        final List<Post> posts = await postClient(
          scriptedSearchDio(
            requests,
            (params) => searchPage([int.parse(params['page'] as String)]),
          ),
        ).page(page: 1, query: {'tags': tags});
        expect(posts.map((post) => post.id), [1], reason: tags);
        expect(requests.map((params) => params['cat']), cats, reason: tags);
        expect(
          requests.every((params) => params['_path'] == '/browse/'),
          isTrue,
          reason: tags,
        );
      }
    });

    test('Video keeps t-image figures FA returns, typed as image', () async {
      // Regression 48663728450 vs 48580653616: the old build
      // kept every figure the type-video search returned
      // (relabelling it mp4); dropping class mismatches
      // emptied Video because embedded-video submissions are
      // served as t-image figures. Content must return, with
      // the real image ext instead of a fake mp4 badge.
      final List<Map<String, dynamic>> requests = [];
      final PostClient client = postClient(
        scriptedSearchDio(requests, (params) {
          return searchPage([int.parse(params['page'] as String)]);
        }),
      );

      final page1 = await client.page(
        page: 1,
        query: const {'tags': 'type:video'},
      );
      expect(page1.map((post) => post.id), [1]);
      expect(page1.single.ext, 'jpg');
      expect(
        (await client.page(
          page: 2,
          query: const {'tags': 'type:video'},
        )).map((post) => post.id),
        [2],
      );
      // Video without a keyword reads Browse animation
      // cats 37+38+39: type-video search only filters with
      // a keyword and q=* is empty ("No posts", phone
      // 2026-12-11). Never the empty-q recent grid.
      expect(requests.map((params) => params['cat']), [
        '37',
        '38',
        '39',
        '37',
        '38',
        '39',
      ]);
      expect(
        requests.every(
          (params) => params['_path'] == '/browse/' && params['q'] == null,
        ),
        isTrue,
      );
    });

    test(
      'Video chip empty Browse is honestly empty, no fallback grid',
      () async {
        // Serving recent uploads under the Video chip is what
        // made every chip identical (phone 2026-12-11).
        final List<Map<String, dynamic>> requests = [];
        // All three animation cats empty on page 1 is the
        // Browse page-1 error, never a fallback grid.
        await expectLater(
          postClient(
            scriptedSearchDio(requests, (params) => emptySearch),
          ).page(page: 1, query: const {'tags': 'type:video'}),
          throwsA(isA<UnsupportedError>()),
        );
        expect(requests.map((params) => params['cat']), ['37', '38', '39']);
        expect(requests.every((params) => params['q'] == null), isTrue);
      },
    );

    test('Image and Music chips filter by Browse category', () async {
      // HAR 2026-12-11: cat=1 is All, not Visual Art. Image
      // reads Browse All (cat=0) keeping image figures;
      // Music merges Music=16 + Podcasts=17.
      final List<Map<String, dynamic>> imageRequests = [];
      final List<Post> imagePosts = await postClient(
        scriptedSearchDio(
          imageRequests,
          (params) => searchPage([1], typeClass: 't-text') + searchPage([2]),
        ),
      ).page(page: 1, query: const {'tags': 'type:image'});
      expect(imagePosts.map((post) => post.id), [2]);
      expect(imageRequests.single['_path'], '/browse/');
      expect(imageRequests.single['cat'], '0');
      expect(imageRequests.single.containsKey('q'), isFalse);

      final List<Map<String, dynamic>> musicRequests = [];
      final List<Post> musicPosts = await postClient(
        scriptedSearchDio(musicRequests, (params) => searchPage([1])),
      ).page(page: 1, query: const {'tags': 'type:music'});
      expect(musicPosts.map((post) => post.id), [1]);
      expect(musicRequests.map((params) => params['cat']), ['16', '17']);
    });
    test('every type chip keeps returned figures and paginates', () async {
      // Common regression pattern (Video and Music both
      // "No posts" on phone): dropping class mismatches
      // emptied any chip whose FA figures lag the checkbox.
      // All chips read Browse categories without a keyword
      // (Video = animation 37+38+39). All keep
      // every returned figure with its real type.
      for (final String tags in [
        '',
        'type:image',
        'type:video',
        'type:music',
        'type:reading',
        'type:web',
      ]) {
        final List<Map<String, dynamic>> requests = [];
        final PostClient client = postClient(
          scriptedSearchDio(requests, (params) {
            if (params['next_page'] == 'Next') return searchPage([2]);
            // Browse chips page directly; Reading merges the
            // story+poetry cats (dedupe collapses repeats).
            return searchPage([int.parse(params['page'] as String)]);
          }),
        );
        final page1 = await client.page(page: 1, query: {'tags': tags});
        expect(page1.map((post) => post.id), [1], reason: tags);
        expect(page1.single.ext, 'jpg', reason: tags);
        expect(
          (await client.page(
            page: 2,
            query: {'tags': tags},
          )).map((post) => post.id),
          [2],
          reason: tags,
        );
      }
    });
    test(
      'Web without keyword browses Flash category, paged directly',
      () async {
        // Phone 2026-12-10: Web content showed normal images and
        // cut. q=* is empty and the empty-q fallback is recent
        // uploads ignoring type-flash, so operator-free Web must
        // use Browse cat=7 (Flash) with direct target pages.
        final List<Map<String, dynamic>> requests = [];
        final PostClient client = postClient(
          scriptedSearchDio(requests, (params) {
            return searchPage([
              int.parse(params['page'] as String),
            ], typeClass: 't-flash');
          }),
        );

        final page1 = await client.page(
          page: 1,
          query: const {'tags': 'type:web'},
        );
        final page2 = await client.page(
          page: 2,
          query: const {'tags': 'type:web'},
        );
        expect(page1.single.ext, 'swf');
        expect(page2.single.id, 2);
        expect(
          requests.map(
            (params) => (
              params['_path'],
              params['cat'],
              params['page'],
              params['next_page'],
              params['q'],
            ),
          ),
          [
            ('/browse/', '7', '1', null, null),
            ('/browse/', '40', '1', null, null),
            ('/browse/', '7', '2', null, null),
            ('/browse/', '40', '2', null, null),
          ],
        );
        expect(
          requests.every(
            (params) =>
                params['rating_general'] == '1' &&
                params['rating_mature'] == '1' &&
                params['rating_adult'] == '1' &&
                params['per_page'] == '72',
          ),
          isTrue,
        );
      },
    );

    test('Web keyword search stays on search and keeps t-image', () async {
      // Dragon HAR: type-flash keyword search legitimately
      // returns some t-image figures; those stay, typed image.
      final List<Map<String, dynamic>> requests = [];
      final PostClient client = postClient(
        scriptedSearchDio(requests, (params) => searchPage([1])),
      );

      final posts = await client.page(
        page: 1,
        query: const {'tags': 'type:web dragon'},
      );
      expect(posts.single.ext, 'jpg');
      expect(requests.single['_path'], '/search/');
      expect(requests.single['q'], '@keywords dragon');
      expect(requests.single['type-flash'], '1');
    });

    test(
      'Reading without keyword browses Story and Poetry categories',
      () async {
        // Phone 2026-12-10/11: Reading showed the same grid
        // as every other chip, then "No more posts". Without
        // a keyword the search checkboxes do not filter;
        // Browse categories do (Story=13, Poetry=14, Prose=15), read
        // in lockstep and merged, writings kept as txt.
        final List<Map<String, dynamic>> requests = [];
        final PostClient client = postClient(
          scriptedSearchDio(requests, (params) {
            final int page = int.parse(params['page'] as String);
            return switch ((params['cat'], page)) {
              ('13', 1) => searchPage([1], typeClass: 't-text'),
              ('14', 1) => searchPage([2], typeClass: 't-text'),
              ('15', 1) => searchPage([5], typeClass: 't-text'),
              ('13', 2) => searchPage([3], typeClass: 't-text'),
              _ => searchPage([4], typeClass: 't-text'),
            };
          }),
        );

        final page1 = await client.page(
          page: 1,
          query: const {'tags': 'type:reading'},
        );
        final page2 = await client.page(
          page: 2,
          query: const {'tags': 'type:reading'},
        );

        expect(page1.map((post) => post.id), [1, 2, 5]);
        expect(page2.map((post) => post.id), [3, 4]);
        expect(
          [...page1, ...page2].map((post) => post.ext),
          everyElement('txt'),
        );
        expect(
          requests.map(
            (params) =>
                (params['_path'], params['cat'], params['page'], params['q']),
          ),
          [
            ('/browse/', '13', '1', null),
            ('/browse/', '14', '1', null),
            ('/browse/', '15', '1', null),
            ('/browse/', '13', '2', null),
            ('/browse/', '14', '2', null),
            ('/browse/', '15', '2', null),
          ],
        );
        for (final Map<String, dynamic> params in requests) {
          expect(params['rating_general'], '1');
          expect(params.containsKey('type-story'), isFalse);
          expect(params.containsKey('type-poetry'), isFalse);
        }
      },
    );
  });

  group('favorites username', () {
    test('pools favorites use the session user, not the stored name', () async {
      // Phone 2026-12-10: pools failed with User "okamiarata"
      // was not found — another source's username stored on
      // the FA identity. The session navigation names the
      // real account; favorites must ask for that user.
      final List<String> paths = [];
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            paths.add(options.uri.path);
            final String body = options.uri.path == '/'
                ? '<html><body><div class="mobile-navigation">'
                      '<div class="aligncenter"><h2>'
                      '<a href="/user/realfa/">RealFA</a>'
                      '</h2></div></div></body></html>'
                : '<html><body><div class="mobile-navigation">'
                      '<div class="aligncenter"><h2>'
                      '<a href="/user/realfa/">RealFA</a>'
                      '</h2></div></div>'
                      '<figure id="sid-9" class="r-general t-image">'
                      '<b><u><a href="/view/9/">'
                      '<img src="https://t.furaffinity.net/9.jpg" '
                      'data-width="400" data-height="300"></a></u></b>'
                      '<figcaption><p><a href="/view/9/">Fav</a></p>'
                      '<p><a href="/user/artist/">Artist</a></p>'
                      '</figcaption></figure></body></html>';
            handler.resolve(
              Response(requestOptions: options, statusCode: 200, data: body),
            );
          },
        ),
      );

      final List<Post> posts = await postClient(dio).favorites(page: 1);
      expect(posts.map((post) => post.id), [9]);
      expect(paths, ['/', '/favorites/realfa/']);
    });
  });

  group('closed client', () {
    test(
      'a closed Dio surfaces as a distinct closed-client error, not a plain fetch failure',
      () async {
        final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
        dio.close();
        await expectLater(
          postClient(dio).get(id: 49338772),
          throwsA(isA<FurAffinityClientClosedException>()),
        );
      },
    );
  });
}
