import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1203 HAR (Okami 2026-12-30 13:01 CST, values
/// redacted): favourite POST/DELETE
/// /favorites/<kind>/<id>/favorite {active}; playlist
/// entries/create type/id, suggest terms+q, create
/// POST /playlists type/id/title, existing POST
/// /playlists/<id>/entries type/id.
void main() {
  setUpAll(initializeTestApp);
  const String pageUrl = 'https://www.newgrounds.com/art/view/a/work';
  String page({bool active = false}) =>
      '<html><head><meta name="csrf-token" content="tok"></head><body>'
      '<button class="fave-btn${active ? ' active' : ''}" '
      'data-url="/favorites/art/1203/favorite">Favorite</button>'
      '<a href="/playlists/entries/create?type=4&id=1203&isAjaxRequest=1">'
      'Add to Playlist</a></body></html>';

  Post post() => Post(
    id: 1203,
    file: null,
    sample: null,
    preview: null,
    width: 100,
    height: 100,
    ext: 'png',
    size: 0,
    variants: null,
    tags: const {},
    uploaderId: 0,
    uploaderName: 'artist',
    createdAt: DateTime.utc(2026),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: 'work',
    sources: const [pageUrl],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );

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

  test('HAR favourite route and playlist target discovered', () {
    final NewgroundsFavoriteForm? form = newgroundsFavoriteFormFromPageHtml(
      page(active: true),
      pageUrl: pageUrl,
    );
    expect(
      form?.action,
      'https://www.newgrounds.com/favorites/art/1203/favorite',
    );
    expect(form?.alreadyFavorited, isTrue);
    expect(form?.method, 'DELETE');
    final NewgroundsPlaylistTarget? target =
        newgroundsPlaylistTargetFromPageHtml(page());
    expect(target?.type, 4);
    expect(target?.id, 1203);
    expect(
      newgroundsPlaylistSuggestToken(
        "data: [{ name: 'q', value: \"opaque\" }]",
      ),
      'opaque',
    );
    expect(
      newgroundsPlaylistOptionsFromSuggest({'status': 'success', 'data': null}),
      isEmpty,
    );
    expect(
      newgroundsPlaylistOptionsFromSuggest({
        'data': [
          {'label': 'Mine', 'value': 7},
        ],
      }).single.id,
      7,
    );
  });

  test('unlike DELETEs favourite route, confirmed by active', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      ((o) => o.method == 'GET', (o) => _body(page(active: true))),
      (
        (o) => o.method == 'DELETE',
        (o) => _body('{"active":false,"fave_type":"favorite"}'),
      ),
    ]);
    await clientFor(adapter).newgroundsSetFavorite(post(), favorite: false);
    expect(adapter.requests.last.method, 'DELETE');
    expect(adapter.requests.last.uri.path, '/favorites/art/1203/favorite');
  });

  test('create playlist posts type/id/title', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      ((o) => o.method == 'GET', (o) => _body(page())),
      ((o) => o.method == 'POST', (o) => _body('{"id":9}', status: 201)),
    ]);
    await clientFor(adapter).newgroundsAddToPlaylist(post(), newTitle: 'Mine');
    final RequestOptions req = adapter.requests.last;
    expect(req.uri.path, '/playlists');
    expect(req.data, {'type': 4, 'id': 1203, 'title': 'Mine'});
  });

  test('suggest then add to existing playlist entry', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      (
        (o) => o.uri.path == '/playlists/entries/create',
        (o) => _body("data: [{ name: 'q', value: \"opaque\" }]"),
      ),
      (
        (o) => o.uri.path == '/playlists/suggest',
        (o) =>
            _body('{"status":"success","data":[{"label":"Mine","value":7}]}'),
      ),
      ((o) => o.method == 'GET', (o) => _body(page())),
      ((o) => o.method == 'POST', (o) => _body('{}')),
    ]);
    final PostClient client = clientFor(adapter);
    final List<NewgroundsPlaylistOption> options = await client
        .newgroundsPlaylistSuggest(post(), 'Mi');
    expect(options.single.title, 'Mine');
    await client.newgroundsAddToPlaylist(post(), playlistId: options.single.id);
    expect(adapter.requests.last.uri.path, '/playlists/7/entries');
    expect(adapter.requests.last.data, {'type': 4, 'id': 1203});
  });
}

ResponseBody _body(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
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
    return _body('not found', status: 404);
  }

  @override
  void close({bool force = false}) {}
}
