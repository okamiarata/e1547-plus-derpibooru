import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// §888 Pawchive likes missing from Favourites (Okami
/// 2026-12-21 18:27 CST: «Le di likes a posts en
/// pawchive y no aparecen en favourites»). The write
/// only noted the heart key; Favourites served the
/// card list cached at first load for the whole run.
/// Fixtures are synthetic; the cookie is a placeholder.
class _Fake implements HttpClientAdapter {
  final List<({String id, String title})> favPosts = [
    (id: '111', title: 'Old favourite'),
  ];
  final List<({String id, String name})> favCreators = [];
  int favoritesReads = 0;

  String _postCards() => [
    for (final fav in favPosts)
      '<article class="post-card post-card--preview" '
          'data-id="${fav.id}" data-service="patreon" '
          'data-user="222">'
          '<img class="post-card__image" '
          'src="https://img.pawchive.pw/thumbnail/data/a/b.jpg">'
          '<header class="post-card__header">${fav.title}</header>'
          '<time datetime="2026-12-21 10:00:00"></time>'
          '</article>',
  ].join();

  String _creatorCards() => [
    for (final fav in favCreators)
      '<a class="user-card " href="/patreon/user/${fav.id}" '
          'data-id="${fav.id}" data-service="patreon">'
          '<div class="user-card__name">${fav.name}</div></a>',
  ].join();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String path = options.uri.path;
    if (path == '/favorites') {
      favoritesReads++;
      final bool posts = options.uri.queryParameters['type'] == 'post';
      return ResponseBody.fromString(
        posts ? _postCards() : _creatorCards(),
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    }
    if (path.startsWith('/api/v1/favorites/post/')) {
      final String id = path.split('/').last;
      if (options.method == 'POST') {
        favPosts.insert(0, (id: id, title: 'New like'));
      } else {
        favPosts.removeWhere((fav) => fav.id == id);
      }
      return ResponseBody.fromString('', 204);
    }
    return ResponseBody.fromString(
      '{}',
      404,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

PostClient _client(_Fake adapter) {
  final Dio dio = Dio()..httpClientAdapter = adapter;
  const Identity identity = Identity(
    id: 1,
    host: 'https://pawchive.pw',
    username: '',
    headers: {'cookie': 'session=synthetic'},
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

void main() {
  test('§888 like made in the app appears in Favourites', () async {
    final _Fake adapter = _Fake();
    final PostClient client = _client(adapter);

    final List<Post> before = await client.favorites(page: 1);
    expect(before.map((post) => post.description), ['Old favourite']);

    const PawchiveRef liked = PawchiveRef(
      service: 'patreon',
      creatorId: '222',
      postId: '999',
    );
    pawchiveRegisterRef(liked);
    await client.addFavorite(liked.appId());
    expect(pawchiveFavoritesDirty, isTrue);

    final List<Post> after = await client.favorites(page: 1);
    expect(after.map((post) => post.description), [
      'New like',
      'Old favourite',
    ]);
    expect(after.every((post) => post.isFavorited), isTrue);
    expect(pawchiveFavoritesDirty, isFalse);

    // Unlike is reflected too, not only the heart key.
    const PawchiveRef old = PawchiveRef(
      service: 'patreon',
      creatorId: '222',
      postId: '111',
    );
    pawchiveRegisterRef(old);
    await client.removeFavorite(old.appId());
    final List<Post> trimmed = await client.favorites(page: 1);
    expect(trimmed.map((post) => post.description), ['New like']);
  });

  test('§888 creator note dirties Follows into a reload', () async {
    final _Fake adapter = _Fake();
    final PostClient client = _client(adapter);

    expect(await client.pawchiveFavoriteCreators(), isEmpty);
    final int readsBefore = adapter.favoritesReads;

    // The creator write landed on the site; noting it
    // must make the next Follows read reload instead
    // of serving the cached empty list.
    adapter.favCreators.add((id: '222', name: 'Synthetic Creator'));
    client.pawchiveNoteCreatorFavorite('patreon:222', favorite: true);
    final List<PawchiveCreator> follows = await client
        .pawchiveFavoriteCreators();
    expect(follows.map((creator) => creator.name), ['Synthetic Creator']);
    expect(adapter.favoritesReads, greaterThan(readsBefore));
  });
}
