import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1147 (Okami 2026-12-28 12:26 CST, PC Bluesky Anonymous
/// «Failed to load posts»): guest Home must not die on the
/// public CDN refusing Discover.
void main() {
  setUpAll(() async {
    initializeTestApp();
  });
  setUp(clearBlueskyPostRefs);

  Map<String, dynamic> postView(String rkey) => {
    'uri': 'at://did:plc:artist/app.bsky.feed.post/$rkey',
    'cid': 'bafy$rkey',
    'author': {'did': 'did:plc:artist', 'handle': 'artist.bsky.social'},
    'record': {
      r'$type': 'app.bsky.feed.post',
      'text': 'hello',
      'createdAt': '2026-12-01T12:00:00.000Z',
    },
    'embed': {
      r'$type': 'app.bsky.embed.images#view',
      'images': [
        {
          'thumb': 'https://cdn.bsky.app/thumb.jpg',
          'fullsize': 'https://cdn.bsky.app/full.jpg',
          'aspectRatio': {'width': 800, 'height': 600},
        },
      ],
    },
    'labels': <dynamic>[],
  };

  PostClient clientFor(_FakeAdapter adapter) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://bsky.app'));
    dio.httpClientAdapter = adapter;
    final Identity identity = const Identity(id: 1, host: 'https://bsky.app', username: null, headers: null);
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

  test('guest 403 on public CDN retries uncached AppView', () async {
    final _FakeAdapter adapter = _FakeAdapter({
      'app.bsky.feed.getFeed': (options) {
        if (options.uri.host == 'public.api.bsky.app') {
          return _json({'error': 'Forbidden'}, status: 403);
        }
        expect(options.uri.host, 'api.bsky.app');
        return _json({
          'feed': [
            {'post': postView('one')},
          ],
        });
      },
    });
    final List<Post> posts = await clientFor(adapter).page();
    expect(posts, hasLength(1));
    expect(adapter.requests, hasLength(2));
  });

  test('guest Discover refused on both hosts falls to Hot Classic', () async {
    final _FakeAdapter adapter = _FakeAdapter({
      'app.bsky.feed.getFeed': (options) {
        final String feed = options.uri.queryParameters['feed'] ?? '';
        if (feed.endsWith('/whats-hot')) {
          return _json({'error': 'AuthMissing'}, status: 403);
        }
        expect(feed, blueskyHotClassicFeedUri);
        return _json({
          'feed': [
            {'post': postView('two')},
          ],
        });
      },
    });
    final List<Post> posts = await clientFor(adapter).page();
    expect(posts, hasLength(1));
    expect(posts.single.sources.single, contains('/post/two'));
  });

  test('guest search still honest when both hosts refuse', () async {
    final _FakeAdapter adapter = _FakeAdapter({
      'app.bsky.feed.searchPosts': (_) =>
          _json({'error': 'AuthMissing'}, status: 403),
    });
    await expectLater(
      clientFor(adapter).page(query: {'tags': '#furry'}),
      throwsA(isA<BlueskyGuestSearchException>()),
    );
  });
}

ResponseBody _json(Map<String, dynamic> body, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final Map<String, ResponseBody Function(RequestOptions options)> handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final MapEntry<String, ResponseBody Function(RequestOptions)> entry
        in handlers.entries) {
      if (options.uri.path.endsWith(entry.key)) {
        return entry.value(options);
      }
    }
    return _json({'error': 'NotFound'}, status: 404);
  }

  @override
  void close({bool force = false}) {}
}
