import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// §224: Timeline only worked on e621/e926/blep and Bluesky.
/// Subscriptions are stored as the source's own search query
/// (`artist:<name>`, `user:<name>`, plain tags); byTags dropped
/// colon queries and joined plain tags with Danbooru `~tag`
/// syntax everywhere else.
void main() {
  setUpAll(initializeTestApp);

  Map<String, dynamic> image(int id, String created) => {
    'id': id,
    'created_at': created,
    'width': 100,
    'height': 100,
    'format': 'jpg',
    'tags': ['safe'],
    'uploader': 'someone',
    'representations': {'full': 'https://example.com/$id.jpg'},
  };

  test('Derpibooru byTags searches artist: and plain subscriptions', () async {
    final _FakeAdapter adapter = _FakeAdapter((options) {
      final String q = options.uri.queryParameters['q'] ?? '';
      if (q.contains('broken')) {
        return _json('{}', status: 404);
      }
      final List<Map<String, dynamic>> images = q.contains('artist:')
          ? [image(1, '2026-01-01T00:00:00Z'), image(2, '2026-01-03T00:00:00Z')]
          : [
              image(2, '2026-01-03T00:00:00Z'),
              image(3, '2026-01-04T00:00:00Z'),
            ];
      return _json(jsonEncode({'total': images.length, 'images': images}));
    });
    const Identity identity = Identity(
      id: 1,
      host: 'https://derpibooru.org',
      username: null,
      headers: null,
    );
    Dio dio() =>
        Dio(BaseOptions(baseUrl: 'https://derpibooru.org'))
          ..httpClientAdapter = adapter;
    final PostClient client = PostClient(
      dio: dio(),
      pools: PoolClient(dio: dio(), identity: identity),
      traits: ValueNotifier<Traits>(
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

    final List<Post> posts = await client.byTags(
      tags: ['artist:someone', 'pony', 'artist:broken', 'rating:e'],
    );
    // Merged, deduped, newest first; the broken subscription
    // does not kill the Timeline and rating: is not searched.
    expect(posts.map((post) => post.id), [3, 2, 1]);
    expect(adapter.requests, hasLength(3));
    expect(
      adapter.requests.every(
        (options) => !(options.uri.queryParameters['q'] ?? '').contains('~'),
      ),
      isTrue,
    );
  });
}

ResponseBody _json(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}
