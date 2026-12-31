import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1223 (Okami 2026-12-30 14:45 CST, PC build §1190–§1221:
/// «No carga furaffinity con sesión todavia»): the preset host
/// is the apex, FurAffinity serves on www and redirects
/// apex -> www. Dio dropped the Cookie header on that
/// cross-host redirect and the §1190 hidden seed was host-only
/// on the apex, invisible on www — both legs landed signed
/// out with a live saved session.
void main() {
  setUpAll(initializeTestApp);

  const Identity identity = Identity(
    id: 1,
    host: 'https://furaffinity.net',
    username: 'tester',
    headers: {'Cookie': 'a=1; b=2; cf_clearance=3'},
  );
  final String loggedOut = File(
    'test/post/data/fixtures/fa/loggedout.html',
  ).readAsStringSync();
  final String view = File(
    'test/post/data/fixtures/fa/view.html',
  ).readAsStringSync();

  Dio scriptedDio(
    Future<Response> Function(RequestOptions) respond,
    List<Uri> seen,
  ) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          seen.add(options.uri);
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

  PostClient client(
    Dio dio,
    Future<String> Function({
      required String host,
      required String url,
      Map<String, String> seedCookies,
      Map<String, String> seedWebStorage,
    })
    readDocument,
  ) => PostClient(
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
    furAffinityWebReadDocument: readDocument,
  );

  test('Dio FA read goes to canonical www, never the apex', () async {
    final List<Uri> seen = [];
    final Dio dio = scriptedDio(
      (options) async =>
          Response(requestOptions: options, statusCode: 200, data: view),
      seen,
    );
    final Post post = await client(
      dio,
      ({
        required host,
        required url,
        seedCookies = const {},
        seedWebStorage = const {},
      }) async => view,
    ).get(id: 49338772);
    expect(post.id, 49338772);
    expect(seen, isNotEmpty);
    expect(seen.every((uri) => uri.host == 'www.furaffinity.net'), isTrue);
  });

  test('hidden FA read seeds on www with cookies + storage', () async {
    String? seededHost;
    String? seededUrl;
    Map<String, String>? seeded;
    final List<Uri> seen = [];
    final Dio dio = scriptedDio(
      (options) async =>
          Response(requestOptions: options, statusCode: 200, data: loggedOut),
      seen,
    );
    final Post post = await client(dio, ({
      required host,
      required url,
      seedCookies = const {},
      seedWebStorage = const {},
    }) async {
      seededHost = host;
      seededUrl = url;
      seeded = seedCookies;
      return view;
    }).get(id: 49338772);
    expect(post.id, 49338772);
    expect(seededHost, 'www.furaffinity.net');
    expect(Uri.parse(seededUrl!).host, 'www.furaffinity.net');
    expect(seeded, containsPair('a', '1'));
    expect(seeded, containsPair('b', '2'));
  });

  test('headless seed covers the www twin, desktop read polls', () {
    final String desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    expect(desktop, contains("'www.\$host'"));
    expect(desktop, contains('seedDomains'));
    final String web = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    expect(web, contains('loggedin_user_avatar'));
    expect(web, contains('for (let i = 0; i < 24 && challenged(); i++)'));
  });
}
