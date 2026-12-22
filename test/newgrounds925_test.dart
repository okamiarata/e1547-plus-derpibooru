import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §925 (Okami 2026-12-22 11:41–11:43 CST, §923–§924
/// on the phone): a Newgrounds movie and a podcast
/// opened as their cover webp (no player, no audio
/// bar), and the Reading chip errored instead of
/// showing No Posts.
void main() {
  setUpAll(initializeTestApp);

  String portalCard(int id, String author) =>
      '<div class="portalsubmission-cell"><a '
      'href="https://www.newgrounds.com/portal/view/$id" '
      'title="portal-$id"><img src="https://picon.ngfiles.com/'
      '1/flash_${id}_card.webp"><h4>portal-$id</h4>'
      '<span>By $author</span></a></div>';

  String audioCard(int id, String author) =>
      '<li><a href="https://www.newgrounds.com/audio/listen/$id" '
      'title="audio-$id"><img src="https://aicon.ngfiles.com/'
      '1/${id}_medium.webp"><h4>audio-$id</h4>'
      '<span>by <strong>$author</strong></span></a></li>';

  test('§925 movie/audio cards are cover-only partials, '
      'games open their portal, art keeps its file', () {
    final Post movie = newgroundsPostsFromSocialHtml(
      portalCard(1069520, 'Taillou-and-coris'),
      section: 'movies',
    ).single;
    expect(movie.ext, 'mp4');
    expect(movie.file, isNull);
    expect(movie.preview, contains('flash_1069520_card.webp'));
    expect(isNewgroundsPartialPost(movie), isTrue);
    expect(movie.type, PostType.video);

    final Post podcast = newgroundsPostsFromSocialHtml(
      audioCard(1659322, 'Oceanview56'),
      section: 'podcasts',
    ).single;
    expect(podcast.ext, 'mp3');
    expect(podcast.file, isNull);
    expect(isNewgroundsPartialPost(podcast), isTrue);
    expect(podcast.type, PostType.audio);

    final Post game = newgroundsPostsFromSocialHtml(
      portalCard(42, 'maker'),
      section: 'games',
    ).single;
    expect(game.ext, 'swf');
    expect(game.file, 'https://www.newgrounds.com/portal/view/42');
    expect(isNewgroundsPartialPost(game), isFalse);

    // Unsectioned portal card (search/feed): partial
    // too, its kind resolves at detail time.
    final Post unknown = newgroundsPostsFromSocialHtml(
      portalCard(7, 'someone'),
    ).single;
    expect(unknown.file, isNull);
    expect(isNewgroundsPartialPost(unknown), isTrue);
  });

  test('§925 page/JSON media parsers rank the playable file', () {
    final ({String url, String ext})? movie = newgroundsMediaFromPageHtml(
      r'var embed_controller = new embedController('
      r'[{"url":"https:\/\/uploads.ungrounded.net\/alternate\/1\/'
      r'2_alternate_3.mov"}]);'
      '<source src="https://uploads.ungrounded.net/alternate/1/'
      '2_alternate_3.1080p.mp4?123">',
      audio: false,
    );
    expect(movie?.ext, 'mp4');
    expect(movie?.url, contains('.1080p.mp4'));

    final ({String url, String ext})? audio = newgroundsMediaFromPageHtml(
      r'[{"url":"https:\/\/audio.ngfiles.com\/1659000\/'
      r'1659322_The-Oceanview-Podcast.mp3"}]',
      audio: true,
    );
    expect(audio?.ext, 'mp3');
    expect(audio?.url, contains('audio.ngfiles.com'));

    // A bot wall names no media: null, never the cover.
    expect(
      newgroundsMediaFromPageHtml('<title>Just a moment</title>', audio: false),
      isNull,
    );

    final media = newgroundsMediaFromVideoJson({
      'sources': {
        '360': 'https://uploads.ungrounded.net/a/b.360p.mp4',
        '1080': {'url': 'https://uploads.ungrounded.net/a/b.1080p.mp4'},
      },
    });
    expect(media?.url, contains('.1080p.mp4'));
    expect(media?.variants?.keys, containsAll(['1080p', '360p']));
    expect(newgroundsMediaFromVideoJson({'sources': {}}), isNull);
  });

  group('client', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://www.newgrounds.com',
      username: null,
      headers: null,
    );

    PostClient clientFor(_FakeAdapter adapter) => PostClient(
      dio: Dio()..httpClientAdapter = adapter,
      pools: PoolClient(
        dio: Dio()..httpClientAdapter = adapter,
        identity: identity,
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
      identity: identity,
    );

    test('§925 detail resolves movie via portal/video JSON '
        'and podcast via its page', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        final String path = options.uri.path;
        if (path.startsWith('/movies/')) {
          return _body(portalCard(1069520, 'Taillou-and-coris'));
        }
        if (path == '/audio/listen/1659322') {
          return _body(
            r'var embed_controller = new embedController('
            r'[{"url":"https:\/\/audio.ngfiles.com\/1659000\/'
            r'1659322_podcast.mp3"}]);',
          );
        }
        if (path.startsWith('/audio/')) {
          return _body(audioCard(1659322, 'Oceanview56'));
        }
        if (path == '/portal/video/1069520') {
          return _body(
            '{"sources":{"720":"https://uploads.ungrounded.net/'
            'alternate/1/2_alternate_3.720p.mp4"}}',
          );
        }
        return _body('not found', status: 404);
      });
      final PostClient client = clientFor(adapter);

      final Post movieCard = (await client.page(
        query: {'tags': 'type:video'},
      )).single;
      final Post movie = await client.get(id: movieCard.id);
      expect(movie.file, contains('.720p.mp4'));
      expect(movie.ext, 'mp4');
      expect(isNewgroundsPartialPost(movie), isFalse);

      final Post podcastCard = (await client.page(
        query: {'tags': 'type:music'},
      )).first;
      final Post podcast = await client.get(id: podcastCard.id);
      expect(podcast.file, contains('audio.ngfiles.com'));
      expect(podcast.ext, 'mp3');
    });

    test('§925 Reading is empty, real failures still error', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.path.startsWith('/movies/')) {
          return _body('blocked', status: 403);
        }
        return _body('not found', status: 404);
      });
      final PostClient client = clientFor(adapter);
      // No category in Gallery: No Posts, no error,
      // and no request is even made for it.
      expect(await client.page(query: {'tags': 'type:reading'}), isEmpty);
      expect(adapter.requests, isEmpty);
      // A section that exists failing stays an error.
      await expectLater(
        client.page(query: {'tags': 'type:video'}),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('§925 search reads per-conduct pages, not summary', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        final String path = options.uri.path;
        final String page = options.uri.queryParameters['page'] ?? '1';
        if (path == '/search/conduct/art') {
          return _body(
            '<a href="https://www.newgrounds.com/art/view/'
            'someone/furry-$page" title="furry-$page">'
            '<img src="https://art.ngfiles.com/thumbnails/1/'
            '1_full.webp"><span>By someone</span></a>',
          );
        }
        if (path == '/search/conduct/movies') {
          return _body(portalCard(page == '1' ? 11 : 12, 'anim'));
        }
        if (path == '/search/conduct/games') {
          return _body(portalCard(21, 'dev'));
        }
        if (path == '/search/conduct/audio') {
          return _body(audioCard(31, 'singer'));
        }
        return _body('not found', status: 404);
      });
      final PostClient client = clientFor(adapter);

      // All combines conducts; page 2 asks page=2.
      final List<Post> page1 = await client.page(query: {'tags': 'furry'});
      expect(page1, hasLength(4));
      expect(
        adapter.requests.map((r) => r.uri.path),
        isNot(contains('/search/summary')),
      );
      final List<Post> page2 = await client.page(
        page: 2,
        query: {'tags': 'furry'},
      );
      expect(
        page2.map((post) => post.description),
        containsAll(['furry-2', 'portal-12']),
      );
      expect(
        adapter.requests
            .where((r) => r.uri.path.startsWith('/search/conduct/'))
            .every((r) => r.uri.queryParameters['terms'] == 'furry'),
        isTrue,
      );

      // A chip reads only its conduct; Reading is
      // honestly empty with no request at all.
      adapter.requests.clear();
      final List<Post> movies = await client.page(
        query: {'tags': 'furry type:video'},
      );
      expect(movies.single.ext, 'mp4');
      expect(adapter.requests.single.uri.path, '/search/conduct/movies');
      adapter.requests.clear();
      expect(await client.page(query: {'tags': 'furry type:reading'}), isEmpty);
      expect(adapter.requests, isEmpty);
    });

    test('§925 detail naming no media errors honestly', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        final String path = options.uri.path;
        if (path.startsWith('/movies/')) {
          return _body(portalCard(99, 'anim'));
        }
        return _body('<title>Just a moment</title>', status: 403);
      });
      final PostClient client = clientFor(adapter);
      final Post card = (await client.page(
        query: {'tags': 'type:video'},
      )).single;
      await expectLater(
        client.get(id: card.id),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('did not name a playable file'),
          ),
        ),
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
