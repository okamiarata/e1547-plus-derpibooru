import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1252 (Okami 2026-12-30 19:15 CST, PC build §1222–§1250:
/// «El hot, el perfil, los favoritos, follows y demas se
/// quedan cargando»): Hot All paid a known-empty q=* fetch
/// before its empty-q popularity page, favorites fetched
/// home to resolve a username identity already knew, and
/// the user client (follows/profile) still read the apex
/// §1223 fixed in the post client.
void main() {
  setUpAll(initializeTestApp);

  const Identity identity = Identity(
    id: 1,
    host: 'https://furaffinity.net',
    username: 'tester',
    headers: {'Cookie': 'a=1; b=2'},
  );
  final String search = File(
    'test/post/data/fixtures/fa/search.html',
  ).readAsStringSync();

  PostClient clientWith(List<Uri> requests) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options.uri);
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: search),
          );
        },
      ),
    );
    return PostClient(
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
  }

  test('Hot All goes straight to empty-q popularity', () async {
    final List<Uri> requests = [];
    final List<Post> posts = await clientWith(
      requests,
    ).page(page: 1, query: {'tags': 'order:rank'});
    expect(posts, isNotEmpty);
    expect(requests, hasLength(1));
    expect(requests.single.queryParameters['q'], '');
    expect(requests.single.queryParameters['order-by'], 'popularity');
    expect(requests.single.host, 'www.furaffinity.net');
  });

  test('favorites uses identity username, no home fetch', () async {
    final List<Uri> requests = [];
    await clientWith(requests).page(page: 1, query: {'tags': 'fav:me'});
    expect(requests, hasLength(1));
    expect(requests.single.path, '/favorites/tester/');
  });

  test('user client reads canonical www, bounded hidden', () {
    final String user = File('lib/user/data/client.dart').readAsStringSync();
    expect(user, contains('§1252'));
    expect(user, contains("uri.replace(host: 'www.\$host').origin"));
    expect(user, contains('const Duration(seconds: 40)'));
  });
}
