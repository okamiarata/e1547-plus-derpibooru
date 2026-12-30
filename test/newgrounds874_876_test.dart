import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §874–§876 (Okami 2026-12-21 17:09 CST, HARs home/hot
/// art/comics/movies/games/music/voice/podcasts +
/// following feed): no Home/Hot of everything exists,
/// so Home/Hot combine the sections into the existing
/// Gallery categories and Comics go to Pools.
void main() {
  setUpAll(initializeTestApp);

  String artCard(String author, String slug, String rating) =>
      '<div class="portalitem-art-cell"><a '
      'href="https://www.newgrounds.com/art/view/$author/$slug" '
      'title="$slug"><img src="https://art.ngfiles.com/'
      'thumbnails/1/1_full.webp"><div class="icons"><div '
      'class="nohue-ngicon-small-rated-$rating"></div></div>'
      '<h4>$slug</h4><span>By $author</span></a></div>';

  String portalCard(int id, String author) =>
      '<div class="portalsubmission-cell"><a '
      'href="https://www.newgrounds.com/portal/view/$id" '
      'title="portal-$id"><img src="https://picon.ngfiles.com/'
      '1/flash_${id}_card.webp"><h4>portal-$id</h4>'
      '<span>By $author</span><div class="rating"><div '
      'class="nohue-ngicon-small-rated-a"></div></div>'
      '<div class="star-score" title="Score: 4.50/5.00"></div>'
      '</a></div>';

  String audioCard(int id, String author) =>
      '<li><a href="https://www.newgrounds.com/audio/listen/$id" '
      'title="audio-$id"><img src="https://aicon.ngfiles.com/'
      '1/${id}_medium.webp"><h4>audio-$id</h4>'
      '<span>by <strong>$author</strong></span></a></li>';

  test('§874 section routes are the HAR listings', () {
    final Map<String, NewgroundsSection> byKey = {
      for (final NewgroundsSection s in newgroundsSections) s.key: s,
    };
    expect(
      byKey['art']!.url(hot: false, page: 1),
      'https://www.newgrounds.com/art/browse?type=all&'
      'interval=all&genre=0&artist-type=approved&sort=date&suitabilities=etma',
    );
    expect(byKey['art']!.url(hot: true, page: 2), contains('/art/popular?'));
    expect(byKey['art']!.url(hot: true, page: 2), contains('offset=28'));
    expect(byKey['movies']!.url(hot: true, page: 3), contains('offset=40'));
    expect(byKey['games']!.category, 'web');
    expect(byKey['music']!.url(hot: false, page: 2), contains('type=1'));
    expect(byKey['voice']!.url(hot: false, page: 1), contains('type=3'));
    expect(byKey['podcasts']!.url(hot: true, page: 1), contains('type=4'));
    expect(byKey['comics']!.category, 'pools');
    // All combines Gallery sections, never Comics.
    expect(newgroundsSectionsForCategory(null).map((s) => s.key), [
      'art',
      'movies',
      'games',
      'music',
      'voice',
      'podcasts',
    ]);
    expect(newgroundsSectionsForCategory('music').map((s) => s.key), [
      'music',
      'voice',
      'podcasts',
    ]);
    expect(newgroundsSectionsForCategory('reading'), isEmpty);
  });

  test('§874 card author/rating/score and game ext', () {
    final List<Post> art = newgroundsPostsFromSocialHtml(
      artCard('someone', 'a-comic', 'a'),
      section: 'comics',
    );
    expect(art.single.uploaderName, 'someone');
    expect(art.single.rating, Rating.e);
    expect(art.single.description, 'a-comic');
    expect(art.single.tags['general'], contains('newgrounds:comics'));

    final List<Post> game = newgroundsPostsFromSocialHtml(
      portalCard(42, 'maker'),
      section: 'games',
    );
    expect(game.single.ext, 'swf');
    expect(game.single.score, 450);
    expect(game.single.rating, Rating.e);

    final List<Post> audio = newgroundsPostsFromSocialHtml(
      audioCard(7, 'singer'),
      section: 'voice',
    );
    expect(audio.single.uploaderName, 'singer');
    expect(audio.single.tags['general'], contains('audio'));
  });

  group('client', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://www.newgrounds.com',
      username: null,
      headers: null,
    );

    PostClient clientFor(_FakeAdapter adapter, {Identity? as}) => PostClient(
      dio: Dio()..httpClientAdapter = adapter,
      pools: PoolClient(
        dio: Dio()..httpClientAdapter = adapter,
        identity: as ?? identity,
      ),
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
      identity: as ?? identity,
    );

    _FakeAdapter sectionsAdapter() => _FakeAdapter((options) {
      final String path = options.uri.path;
      final String type = options.uri.queryParameters['type'] ?? '';
      if (path == '/art/browse' || path == '/art/popular') {
        return _body(
          type == 'comics'
              ? artCard('comicmaker', 'comic-one', 'e')
              : artCard('artist', 'art-one', 'e') +
                    artCard('artist', 'art-two', 't'),
        );
      }
      if (path.startsWith('/movies/')) return _body(portalCard(100, 'anim'));
      if (path.startsWith('/games/')) return _body(portalCard(200, 'dev'));
      if (path.startsWith('/audio/')) {
        return _body(audioCard(int.parse(type) * 10, 'audio$type'));
      }
      if (path == '/social') {
        return _body(artCard('followed', 'new-work', 'e'));
      }
      if (path.endsWith('favorite-artists-movies')) {
        return _body(portalCard(300, 'followed'));
      }
      return _body('not found', status: 404);
    });

    test('§874 Home combines sections interleaved, no comics', () async {
      final _FakeAdapter adapter = sectionsAdapter();
      final List<Post> posts = await clientFor(adapter).page();
      final List<String> sections = [
        for (final Post post in posts)
          (post.tags['general'] ?? const []).firstWhere(
            (tag) => tag.startsWith('newgrounds:'),
          ),
      ];
      expect(sections, [
        'newgrounds:art',
        'newgrounds:movies',
        'newgrounds:games',
        'newgrounds:music',
        'newgrounds:voice',
        'newgrounds:podcasts',
        'newgrounds:art',
      ]);
      expect(
        adapter.requests.map((r) => r.uri.path),
        isNot(contains('/social')),
      );
    });

    test('§874 Hot + Music chip reads only audio popular', () async {
      final _FakeAdapter adapter = sectionsAdapter();
      final List<Post> posts = await clientFor(
        adapter,
      ).page(query: {'tags': 'order:rank type:music'});
      expect(posts, hasLength(3));
      expect(
        adapter.requests.every((r) => r.uri.path == '/audio/popular'),
        isTrue,
      );
      expect(
        adapter.requests.map((r) => r.uri.queryParameters['type']),
        containsAll(['1', '3', '4']),
      );
    });

    test('§874 Reading points at Pools, Comics loader reads comics', () async {
      final _FakeAdapter adapter = sectionsAdapter();
      final PostClient client = clientFor(adapter);
      // §925: Reading is honestly empty (No Posts),
      // never a Failed-to-load error.
      expect(await client.page(query: {'tags': 'type:reading'}), isEmpty);
      final List<Post> comics = await client.newgroundsComics(hot: true);
      expect(comics.single.description, 'comic-one');
      expect(adapter.requests.last.uri.path, '/art/popular');
      expect(adapter.requests.last.uri.queryParameters['type'], 'comics');
    });

    test('§876 following feed is Post Updates, movies variant', () async {
      final _FakeAdapter adapter = sectionsAdapter();
      const Identity signedIn = Identity(
        id: 2,
        host: 'https://www.newgrounds.com',
        username: 'someone',
        headers: {'cookie': 'session=abc'},
      );
      final PostClient client = clientFor(adapter, as: signedIn);
      final List<Post> feed = await client.page(
        query: {'tags': 'newgrounds:feed'},
      );
      expect(feed.single.description, 'new-work');
      final List<Post> movies = await client.page(
        query: {'tags': 'newgrounds:feed type:video'},
      );
      expect(movies.single.description, 'portal-300');
      expect(
        followedSectionForHost('https://www.newgrounds.com').tags,
        'newgrounds:feed',
      );
    });
  });
}

ResponseBody _body(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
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
