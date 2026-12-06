import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// FA loop-fix tests (round 25, §6 items 1, 2, 3, 5).
///
/// - (1) The hidden-WebView Cloudflare sync persists a clearance
///   rotation but never a `__cf_bm`-only one.
/// - (2) The Dio cookie fold persists a rotation only from a
///   response that proves a signed-in session.
/// - (3) A stored-header write does not rebuild the client: the
///   live Dio stays open under a pending load.
/// - (5) A client rebuild abandons the previous client's cached
///   queries: the next fetch builds a fresh query on the live
///   client.
void main() {
  setUpAll(initializeTestApp);

  const Identity faIdentity = Identity(
    id: 9,
    host: 'https://furaffinity.net',
    username: 'creepygamertip',
    headers: {
      HttpHeaders.cookieHeader: 'a=old-a; b=old-b; cf_clearance=old-clearance',
    },
  );

  String loadFaFixture(String name) =>
      File('test/post/data/fixtures/fa/$name').readAsStringSync();

  group('WebView Cloudflare sync (item 1)', () {
    test('a __cf_bm-only rotation never persists', () {
      expect(
        mergeFurAffinityWebViewCookies(
          existing:
              'a=old-a; b=old-b; cf_clearance=old-clearance; __cf_bm=old-bm',
          live: {'__cf_bm': 'new-bm'},
        ),
        isNull,
      );
    });

    test(
      'a cf_clearance rotation persists with the fresh __cf_bm folded in',
      () {
        expect(
          mergeFurAffinityWebViewCookies(
            existing:
                'a=old-a; b=old-b; cf_clearance=old-clearance; __cf_bm=old-bm',
            live: {'cf_clearance': 'new-clearance', '__cf_bm': 'new-bm'},
          ),
          'a=old-a; b=old-b; cf_clearance=new-clearance; __cf_bm=new-bm',
        );
      },
    );

    test('no change persists nothing', () {
      expect(
        mergeFurAffinityWebViewCookies(
          existing: 'a=old-a; b=old-b; cf_clearance=old-clearance',
          live: {'cf_clearance': 'old-clearance'},
        ),
        isNull,
      );
    });

    test('a clearance rotation persists even with no stored header', () {
      expect(
        mergeFurAffinityWebViewCookies(
          existing: null,
          live: {'cf_clearance': 'new-clearance'},
        ),
        'cf_clearance=new-clearance',
      );
    });
  });

  group('Dio cookie fold (item 2)', () {
    /// A Dio for [faIdentity] whose adapter answers every request
    /// from [answer], recording persisted header rotations.
    (Dio dio, List<Map<String, String>> persisted) faDio(
      Future<ResponseBody> Function(RequestOptions options) answer,
    ) {
      final List<Map<String, String>> persisted = [];
      final Dio dio = createDefaultDio(
        faIdentity,
        onHeadersChanged: (headers) => persisted.add(headers),
      );
      dio.httpClientAdapter = _StubAdapter(answer);
      return (dio, persisted);
    }

    Future<Response<dynamic>> faGet(Dio dio) =>
        dio.get('/', options: Options(responseType: ResponseType.plain));

    test('a rotation from a signed-in page persists', () async {
      final (Dio dio, List<Map<String, String>> persisted) = faDio(
        (options) async => ResponseBody.fromString(
          loadFaFixture('loggedin.html'),
          200,
          headers: {
            'set-cookie': ['b=new-b; Path=/; HttpOnly'],
          },
        ),
      );
      addTearDown(dio.close);

      await faGet(dio);

      expect(persisted, hasLength(1));
      expect(persisted.single[HttpHeaders.cookieHeader], contains('b=new-b'));
      expect(
        dio.options.headers[HttpHeaders.cookieHeader] as String,
        contains('b=new-b'),
      );
    });

    test(
      'a rotation from the login form never persists (in memory only)',
      () async {
        final (Dio dio, List<Map<String, String>> persisted) = faDio(
          (options) async => ResponseBody.fromString(
            loadFaFixture('loggedout.html'),
            200,
            headers: {
              'set-cookie': ['b=anon-b; Path=/; HttpOnly'],
            },
          ),
        );
        addTearDown(dio.close);

        await faGet(dio);

        // The anonymous mint must not overwrite the stored session.
        expect(persisted, isEmpty);
        // ...but the live Dio still carries it for this request's
        // follow-ups, exactly like the pre-existing in-memory fold.
        expect(
          dio.options.headers[HttpHeaders.cookieHeader] as String,
          contains('b=anon-b'),
        );
      },
    );

    test('a __cf_bm-only rotation never persists', () async {
      final (Dio dio, List<Map<String, String>> persisted) = faDio(
        (options) async => ResponseBody.fromString(
          loadFaFixture('loggedin.html'),
          200,
          headers: {
            'set-cookie': ['__cf_bm=new-bm; Path=/; HttpOnly'],
          },
        ),
      );
      addTearDown(dio.close);

      await faGet(dio);

      expect(persisted, isEmpty);
      expect(
        dio.options.headers[HttpHeaders.cookieHeader] as String,
        contains('__cf_bm=new-bm'),
      );
    });

    test('a rotation from a non-HTML response never persists', () async {
      final (Dio dio, List<Map<String, String>> persisted) = faDio(
        (options) async => ResponseBody.fromString(
          'not html at all',
          200,
          headers: {
            'set-cookie': ['b=new-b; Path=/; HttpOnly'],
          },
        ),
      );
      addTearDown(dio.close);

      await faGet(dio);

      // No proof of a signed-in session in the body: in memory only.
      expect(persisted, isEmpty);
      expect(
        dio.options.headers[HttpHeaders.cookieHeader] as String,
        contains('b=new-b'),
      );
    });
  });

  group('silent header persist (item 3)', () {
    late TestEnvironment env;

    setUp(() async => env = await TestEnvironment.start());

    tearDown(() => env.dispose());

    Future<IdentityClient> activatedFaIdentities() async {
      final IdentityClient identities = IdentityClient(database: env.sqlite);
      final Identity identity = await identities.add(
        IdentityRequest(
          host: faIdentity.host,
          username: faIdentity.username,
          headers: faIdentity.headers,
        ),
      );
      await identities.activate(identity.id);
      addTearDown(identities.dispose);
      return identities;
    }

    test('dropCloudflareCookies persists silently (no rebuild)', () async {
      final IdentityClient identities = await activatedFaIdentities();
      int notifications = 0;
      identities.addListener(() => notifications++);

      await dropCloudflareCookies(identities);
      // Let the database stream echo the write back: it must
      // compare equal to the silently-updated identity and notify
      // nobody — the live Dio stays open under a pending load.
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(notifications, 0);
      expect(
        identities.identity.headers?[HttpHeaders.cookieHeader],
        isNot(contains('cf_clearance')),
      );
      expect(
        identities.identity.headers?[HttpHeaders.cookieHeader],
        contains('a=old-a'),
      );
      expect(
        identities.identity.headers?[HttpHeaders.cookieHeader],
        contains('b=old-b'),
      );
    });

    test('replaceSilently updates storage without notifying', () async {
      final IdentityClient identities = await activatedFaIdentities();
      int notifications = 0;
      identities.addListener(() => notifications++);

      await identities.replaceSilently(
        identities.identity.copyWith(
          headers: {
            HttpHeaders.cookieHeader:
                'a=old-a; b=rotated-b; cf_clearance=old-clearance',
          },
        ),
      );
      // Let the database stream echo the write back: it must compare
      // equal to the silently-updated identity and notify nobody.
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(notifications, 0);
      expect(
        identities.identity.headers?[HttpHeaders.cookieHeader],
        contains('b=rotated-b'),
      );
      final Identity? stored = await identities.getOrNull(
        identities.identity.id,
      );
      expect(
        stored?.headers?[HttpHeaders.cookieHeader],
        contains('b=rotated-b'),
      );

      // A notified replace still notifies, for real identity changes.
      await identities.replace(
        identities.identity.copyWith(username: 'creepygamertip2'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(notifications, 1);
    });

    testWidgets(
      'a stored-header write does not close the Dio under a pending load',
      (tester) async {
        final IdentityClient identities = IdentityClient(database: env.sqlite);
        final Identity identity = await identities.add(
          IdentityRequest(
            host: faIdentity.host,
            username: faIdentity.username,
            headers: faIdentity.headers,
          ),
        );
        final TraitsClient traitsClient = TraitsClient(
          database: env.sqlite,
          onCreate: (id) async => TraitsRequest(identity: id),
        );
        // Activate outside the fake-async zone: the drift watch
        // subscription that activate() opens (QueryStream + its
        // Timer.run cache entry) breaks the next pumpWidget when
        // opened inside the fake zone, hanging the test forever.
        // The same applies to the identities activation above.
        await tester.runAsync(() async {
          await identities.activate(identity.id);
          await traitsClient.activate(identities.identity.id);
        });
        addTearDown(identities.dispose);
        addTearDown(traitsClient.dispose);
        final AppStorage storage = AppStorage(
          preferences: await SharedPreferences.getInstance(),
          temporaryFiles: '.',
          queryCache: CachedQuery.asNewInstance(),
          sqlite: env.sqlite,
        );

        final List<Client> seenClients = [];
        await tester.pumpWidget(
          env.app(
            ClientProvider(
              child: Builder(
                builder: (context) {
                  final Client client = context.watch<Client>();
                  seenClients.add(client);
                  return const Scaffold(body: Center(child: Text('probe')));
                },
              ),
            ),
            providers: [
              Provider<AppStorage>.value(value: storage),
              ChangeNotifierProvider<IdentityClient>.value(value: identities),
              ChangeNotifierProvider<TraitsClient>.value(value: traitsClient),
              Provider<ClientFactory>.value(value: ClientFactory()),
            ],
          ),
        );
        await tester.pumpAndSettle();
        expect(seenClients.toSet(), hasLength(1));
        final Client client = seenClients.single;

        // A pending load through the live Dio, parked at a gate in
        // the stub adapter.
        final Completer<ResponseBody> gate = Completer<ResponseBody>();
        client.dio.httpClientAdapter = _StubAdapter(
          (options) async => gate.future,
        );
        late final Future<Response<dynamic>> pending;
        await tester.runAsync(() async {
          pending = client.dio.get(
            '/user/creepygamertip/',
            options: Options(responseType: ResponseType.plain),
          );
          // Let the request reach the adapter (past the 1s pace).
          await Future<void>.delayed(const Duration(milliseconds: 1200));
        });

        // A stored-header write, exactly as the Dio fold invokes it.
        client.onHeadersChanged?.call({
          HttpHeaders.cookieHeader:
              'a=old-a; b=rotated-b; cf_clearance=old-clearance',
        });
        // Let the silent persist write and the database stream echo
        // back: a notified write would rebuild the provider here.
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // The pending load still completes on the same Dio.
        gate.complete(ResponseBody.fromString('ok', 200));
        late final Response<dynamic> result;
        await tester.runAsync(() async {
          result = await pending;
        });
        expect(result.data, 'ok');

        // No rebuild happened: the same client served the whole test.
        expect(seenClients.toSet(), hasLength(1));
        expect(
          identities.identity.headers?[HttpHeaders.cookieHeader],
          contains('b=rotated-b'),
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('queries survive a client rebuild (item 5)', () {
    const Identity e621Identity = Identity(
      id: 1,
      host: 'https://e621.net',
      username: null,
      headers: null,
    );

    PostClient postClientFor(Dio dio) => PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: e621Identity),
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
      identity: e621Identity,
    );

    _StubAdapter jsonListAdapter() => _StubAdapter(
      (options) async => ResponseBody.fromString(
        '[]',
        200,
        headers: {
          'content-type': ['application/json'],
        },
      ),
    );

    test(
      'a rebuild abandons the dead client\'s query; the retry uses the live client',
      () async {
        final CachedQuery cache = CachedQuery.asNewInstance();

        final _StubAdapter adapter1 = jsonListAdapter();
        final Dio dio1 = createDefaultDio(e621Identity, queryCache: cache);
        dio1.httpClientAdapter = adapter1;
        final InfiniteQuery<List<int>, int> query1 = postClientFor(
          dio1,
        ).usePage(query: {'tags': 'test'});
        await query1.fetch();
        expect(
          adapter1.requested.any((url) => url.contains('/posts.json')),
          isTrue,
        );

        // The provider disposes the old client on rebuild.
        dio1.close();

        final _StubAdapter adapter2 = jsonListAdapter();
        final Dio dio2 = createDefaultDio(e621Identity, queryCache: cache);
        dio2.httpClientAdapter = adapter2;
        final InfiniteQuery<List<int>, int> query2 = postClientFor(
          dio2,
        ).usePage(query: {'tags': 'test'});
        // A fresh query key: the new query is not the dead one.
        expect(query2.key, isNot(query1.key));

        // "Try again" after the rebuild fetches through the live client.
        await query2.fetch();
        expect(
          adapter2.requested.any((url) => url.contains('/posts.json')),
          isTrue,
        );
        dio2.close();
      },
    );
  });
}

/// An [HttpClientAdapter] that answers every request from [answer],
/// recording the requested URLs.
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.answer);

  final Future<ResponseBody> Function(RequestOptions options) answer;

  final List<String> requested = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requested.add(options.uri.toString());
    return answer(options);
  }

  @override
  void close({bool force = false}) {}
}
