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

  group('home search empty regression', () {
    const String emptySearch = '''
<html><body>
<div class="mobile-navigation"><div class="aligncenter"><h2><a href="/user/tester/">Tester</a></h2></div></div>
<div id="search-results"><section id="gallery-search-results"></section></div>
</body></html>''';

    Dio searchDio(List<String?> queries, {required bool fallbackWorks}) {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            queries.add(options.queryParameters['q'] as String?);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: fallbackWorks && options.queryParameters['q'] == ''
                    ? loadFixture('search.html')
                    : emptySearch,
              ),
            );
          },
        ),
      );
      return dio;
    }

    test('q=* empty falls back to empty-q recent uploads', () async {
      final List<String?> queries = [];
      final List<Post> posts = await postClient(
        searchDio(queries, fallbackWorks: true),
      ).page(page: 1, query: const {'tags': ''});
      expect(queries, ['*', '']);
      expect(posts, isNotEmpty);
    });

    test('home still empty throws instead of false No posts', () async {
      final List<String?> queries = [];
      await expectLater(
        postClient(
          searchDio(queries, fallbackWorks: false),
        ).page(page: 1, query: const {'tags': ''}),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('no readable submissions'),
          ),
        ),
      );
      expect(queries, ['*', '']);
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
