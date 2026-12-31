import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1190 (Okami 2026-12-30): FurAffinity still did not load on PC
/// after sign-in/Reconnect. Log amendment: SessionDetect ready
/// (a+b, pageProof=true) while Dio parsed signed-out, /browse/
/// died 503, /user/ died 400, and the hidden read logged 'read'
/// before parsing signed-out itself.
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

  Dio scriptedDio(Future<Response> Function(RequestOptions) respond) {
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

  test('hidden FA read is seeded with the saved a+b session', () async {
    Map<String, String>? seeded;
    final Dio dio = scriptedDio((options) async => ok(options, loggedOut));
    final Post post = await client(dio, ({
      required host,
      required url,
      seedCookies = const {},
      seedWebStorage = const {},
    }) async {
      seeded = seedCookies;
      return view;
    }).get(id: 49338772);
    expect(post.id, 49338772);
    expect(seeded, containsPair('a', '1'));
    expect(seeded, containsPair('b', '2'));
    expect(seeded, containsPair('cf_clearance', '3'));
  });

  test('Dio 503 falls to the seeded hidden read', () async {
    Map<String, String>? seeded;
    final Dio dio = scriptedDio((options) async {
      throw DioException(
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: 503),
        type: DioExceptionType.badResponse,
      );
    });
    final Post post = await client(dio, ({
      required host,
      required url,
      seedCookies = const {},
      seedWebStorage = const {},
    }) async {
      seeded = seedCookies;
      return view;
    }).get(id: 49338772);
    expect(post.id, 49338772);
    expect(seeded, containsPair('a', '1'));
  });

  test('strong signed nav wins over a Log In link in feed parse', () {
    const String html =
        '<html><body>'
        '<a href="/user/tester/">tester</a>'
        '<a href="/controls/">Settings</a>'
        '<a href="/logout/">Log Out</a>'
        '<a href="/login/">Log In</a>'
        '</body></html>';
    expect(
      furAffinityLoggedInUser(furAffinityParseHtml(html))?.username,
      'tester',
    );
    const String guest =
        '<html><body><a href="/user/tester/">tester</a>'
        '<a href="/login/">Log In</a></body></html>';
    expect(furAffinityLoggedInUser(furAffinityParseHtml(guest)), isNull);
  });
}
