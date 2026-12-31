import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1235 (Okami 2026-12-30 16:18 CST: «en favourites
/// no se marcan con corazon rojo las que ya tenian
/// favoritos, solo las nuevas»): the account favourites
/// page parsed through the generic card parser, which
/// stamps isFavorited: false, so only this session's
/// merged 5-star votes (§1179) showed red. Everything
/// the site favourites page serves is favourited:
/// marked, shared heart state seeded, and cached so
/// unlike from Favorites resolves the post.
void main() {
  setUpAll(initializeTestApp);
  setUp(() => PostFavoriteState.instance.clear());

  const String favouritesHtml = '''
<html><body>
<div><a href="/art/view/quest101/dog-thing"><img src="https://img.ngfiles.com/a.jpg" alt="dog thing"></a></div>
<div><a href="/art/view/viejillox/sexy-art"><img src="https://img.ngfiles.com/b.jpg" alt="Sexy Art"></a></div>
</body></html>''';

  const String workPage =
      '<html><head><meta name="csrf-token" content="tok"></head><body>'
      '<button class="fave-btn active" '
      'data-url="/favorites/art/1235/favorite">Favorite</button>'
      '</body></html>';

  PostClient clientFor(_FakeAdapter adapter) {
    const Identity identity = Identity(
      id: 1,
      host: 'https://www.newgrounds.com',
      username: 'okamiarata',
      headers: {'Cookie': 'session=abc'},
    );
    Dio dio() =>
        Dio(BaseOptions(baseUrl: 'https://www.newgrounds.com'))
          ..httpClientAdapter = adapter;
    return PostClient(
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
  }

  test(
    'old site favourites all read favourited, shared state seeded',
    () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (o) => o.uri.path.contains('/favorites/art'),
          (o) => _html(favouritesHtml),
        ),
      ]);
      final List<Post> favourites = await clientFor(adapter).favorites(page: 1);
      expect(favourites, hasLength(2));
      expect(favourites.every((p) => p.isFavorited), isTrue);
      for (final Post post in favourites) {
        expect(
          PostFavoriteState.instance.liked(
            host: 'https://www.newgrounds.com',
            username: 'okamiarata',
            postId: post.id,
          ),
          isTrue,
        );
      }
    },
  );

  test('unlike from Favorites resolves the cached old favourite', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      (
        (o) => o.uri.path.contains('/favorites/art'),
        (o) => _html(favouritesHtml),
      ),
      ((o) => o.method == 'GET', (o) => _html(workPage)),
      (
        (o) => o.method == 'DELETE',
        (o) => _html('{"active":false,"fave_type":"favorite"}'),
      ),
    ]);
    final PostClient client = clientFor(adapter);
    final List<Post> favourites = await client.favorites(page: 1);
    await client.removeFavorite(favourites.first.id);
    expect(adapter.requests.last.method, 'DELETE');
    expect(adapter.requests.last.uri.path, '/favorites/art/1235/favorite');
  });
}

ResponseBody _html(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final List<
    (bool Function(RequestOptions), ResponseBody Function(RequestOptions))
  >
  handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final (bool Function(RequestOptions) test, handler) in handlers) {
      if (test(options)) return handler(options);
    }
    return _html('not found', status: 404);
  }

  @override
  void close({bool force = false}) {}
}
