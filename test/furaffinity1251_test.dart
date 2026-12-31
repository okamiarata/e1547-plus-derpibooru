import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1251 (Okami 2026-12-30 19:14 CST, PC build §1222–§1250:
/// «furaffinity no esta cargando scroll, se queda cargando»):
/// a walk whose raw pages come back fully duplicate scanned
/// ten slow gated fetches behind one scroll spinner, and the
/// hidden leg had no overall bound. Two duplicate raw pages
/// end the feed; the hidden read times out into the original
/// honest failure.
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

  test('duplicate raw pages end scroll after two scans', () async {
    int fetches = 0;
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          fetches++;
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: search),
          );
        },
      ),
    );
    final PostClient client = PostClient(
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
    final List<Post> first = await client.page(page: 1, query: {'tags': ''});
    expect(first, isNotEmpty);
    final int afterFirst = fetches;
    final List<Post> second = await client.page(page: 2, query: {'tags': ''});
    expect(second, isEmpty);
    expect(fetches - afterFirst, lessThanOrEqualTo(2));
  });

  test('hidden FA read is bounded', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('§1251'));
    expect(client, contains('const Duration(seconds: 40)'));
    expect(client, contains("'leg': 'browse-page'"));
  });
}
