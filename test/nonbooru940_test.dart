import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/data/initialize.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §940: Pawchive/Newgrounds availability fell through to
/// the booru HEAD /posts.json (+ /users/<name>.json) and
/// 404ed, marking healthy sources unavailable; the
/// artist row asked Newgrounds for similar/artist.json.
/// Thumbnail 404s and Dio receive timeouts escaped as
/// uncaught framework errors.
void main() {
  setUpAll(initializeTestApp);

  const Traits traits = Traits(
    id: 1,
    userId: null,
    denylist: [],
    homeTags: '',
    avatar: null,
    perPage: null,
  );

  Dio stubDio(String baseUrl, List<String> requested) {
    final Dio dio = Dio(BaseOptions(baseUrl: baseUrl));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requested.add(options.uri.path);
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: ''),
          );
        },
      ),
    );
    return dio;
  }

  AccountClient account(Dio dio, Identity identity) => AccountClient(
    dio: dio,
    identity: identity,
    traits: ValueNotifier(traits),
    postsService: PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: identity),
      traits: ValueNotifier(traits),
      identity: identity,
    ),
  );

  test('§940 known non-booru predicate, booru kept', () {
    expect(isKnownNonBooruHost('https://pawchive.pw'), isTrue);
    expect(isKnownNonBooruHost('https://www.newgrounds.com'), isTrue);
    expect(isKnownNonBooruHost('https://toonkotsu.com'), isTrue);
    expect(isKnownNonBooruHost('https://mangadex.org'), isTrue);
    expect(isKnownNonBooruHost('https://e621.net'), isFalse);
    expect(isKnownNonBooruHost('https://my-booru.example'), isFalse);
  });

  test('§940 Pawchive/Newgrounds probe own routes', () async {
    final List<String> paw = [];
    await account(
      stubDio('https://pawchive.pw', paw),
      const Identity(
        id: 1,
        host: 'https://pawchive.pw',
        username: 'okamiarata',
        headers: null,
      ),
    ).available();
    expect(paw, ['/api/v1/posts']);

    final List<String> ng = [];
    await account(
      stubDio('https://www.newgrounds.com', ng),
      const Identity(
        id: 2,
        host: 'https://www.newgrounds.com',
        username: 'okamiarata',
        headers: null,
      ),
    ).available();
    // §1374: the RSS probe retired (404 on a healthy
    // host); Newgrounds proves itself on first load.
    expect(ng, isEmpty);
  });

  test('§940 other known non-booru: no booru probe', () async {
    final List<String> requested = [];
    await account(
      stubDio('https://toonkotsu.com', requested),
      const Identity(
        id: 3,
        host: 'https://toonkotsu.com',
        username: null,
        headers: null,
      ),
    ).available();
    expect(requested, isEmpty);
  });

  test('§940 push/get never ask Pawchive for users.json', () async {
    final List<String> requested = [];
    final AccountClient client = account(
      stubDio('https://pawchive.pw', requested),
      const Identity(
        id: 1,
        host: 'https://pawchive.pw',
        username: 'okamiarata',
        headers: null,
      ),
    );
    await client.push(traits: traits.copyWith(denylist: ['x']));
    expect(await client.get(), isNull);
    expect(requested, isEmpty);
  });

  test('§940 artist row on Newgrounds: no similar route', () async {
    final List<String> requested = [];
    const Identity identity = Identity(
      id: 2,
      host: 'https://www.newgrounds.com',
      username: null,
      headers: null,
    );
    final Dio dio = stubDio('https://www.newgrounds.com', requested);
    final PostClient posts = PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: identity),
      traits: ValueNotifier(traits),
      identity: identity,
    );
    expect(await posts.artistRecommendations(id: 42), isEmpty);
    expect(requested, isEmpty);
  });

  test('§940 transient classification', () {
    expect(
      isTransientFrameworkError(
        DioException(
          requestOptions: RequestOptions(path: '/'),
          type: DioExceptionType.receiveTimeout,
        ),
      ),
      isTrue,
    );
    expect(
      isTransientFrameworkError(
        const HttpException('Invalid statusCode: 404, uri = https://x/y.jpg'),
      ),
      isTrue,
    );
    expect(isTransientFrameworkError(StateError('boom')), isFalse);
    expect(
      isTransientFrameworkError(
        DioException(
          requestOptions: RequestOptions(path: '/'),
          type: DioExceptionType.badResponse,
        ),
      ),
      isFalse,
    );
  });
}
