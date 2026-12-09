import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/sofurry.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phone evidence 2026-12-08: DeviantArt "literature twilight"
/// gave 2 nonadult·NSFW non-literature results, SoFurry
/// "dragon pal" gave title/author-less Adult results whose
/// import failed with the saved session, and Furry Search
/// Engine gave identical results for twilight and hentai.
void main() {
  group('DeviantArt literature search', () {
    test('category word is scope, not a free-text term', () {
      expect(deviantArtLiteratureQuery('literature twilight'), 'twilight');
      expect(deviantArtLiteratureQuery('literatura twilight'), 'twilight');
      expect(deviantArtLiteratureQuery('twilight'), 'twilight');
      expect(deviantArtLiteratureQuery('literature'), 'literature');
    });

    test('RSS keeps literature, decodes entities, nonadult is SFW', () {
      const String rss =
          '<rss><channel>'
          '<item><title>Twilight isn&#039;t literature (2023)</title>'
          '<link>https://www.deviantart.com/mslash67-pro/art/T-1</link>'
          '<description></description>'
          '<media:rating>nonadult</media:rating>'
          '<media:thumbnail url="https://x/t.jpg"/></item>'
          '<item><title>A Twilight Tale</title>'
          '<link>https://www.deviantart.com/author/art/Tale-2</link>'
          '<description>The kingdom of Equestria lay hushed under '
          'the velvet canopy of a Friday night sky.</description>'
          '<media:category>literature/fan-fiction</media:category>'
          '<media:rating>adult</media:rating>'
          '<media:content url="https://x/pre.jpg" medium="image"/>'
          '</item>'
          '<item><title>Picture</title>'
          '<link>https://www.deviantart.com/author/art/Pic-3</link>'
          '<description>short</description>'
          '<media:category>digitalart</media:category>'
          '<media:rating>nonadult</media:rating></item>'
          '</channel></rss>';
      final List<FanficSearchResult> results = deviantArtSearchResultsFromRss(
        rss,
      );
      expect(results, hasLength(1));
      expect(results.single.title, 'A Twilight Tale');
      expect(results.single.nsfw, isTrue);
      expect(results.single.rating, 'adult');
    });

    test('RSS text excerpt without category counts, entity decoded', () {
      const String rss =
          '<rss><channel><item>'
          '<title>Twilight isn&#039;t done</title>'
          '<link>https://www.deviantart.com/author/art/T-9</link>'
          '<description>She opened the old book and the pages '
          'whispered her name in the dark library.</description>'
          '<media:rating>nonadult</media:rating>'
          '</item></channel></rss>';
      final List<FanficSearchResult> results = deviantArtSearchResultsFromRss(
        rss,
      );
      expect(results.single.title, "Twilight isn't done");
      expect(results.single.nsfw, isFalse);
    });

    test('API parser filters category and maps mature', () {
      final List<FanficSearchResult> results = deviantArtSearchResultsFromApi([
        {
          'deviationid': 'uuid-1',
          'url': 'https://www.deviantart.com/author/art/Tale-42',
          'title': 'Tale &#039;42&#039;',
          'category_path': 'literature/fan-fiction',
          'is_mature': false,
          'excerpt': 'Once upon a time.',
          'author': {'username': 'author'},
        },
        {
          'deviationid': 'uuid-2',
          'url': 'https://www.deviantart.com/author/art/Pic-43',
          'title': 'Pic',
          'category_path': 'digitalart/paintings',
          'is_mature': true,
          'author': {'username': 'author'},
        },
      ]);
      expect(results, hasLength(1));
      expect(results.single.externalId, '42');
      expect(results.single.nsfw, isFalse);
      expect(deviantArtDeviationUuid(42), 'uuid-1');
    });
  });

  group('Furry Search Engine query propagation', () {
    String page(String query, List<int> ids) =>
        '<html><head><title>Search $query</title></head><body>'
        '<input name="tags" value="$query">'
        '${ids.map((id) => '<a href="/stories/$id-story-$id">Story $id</a>').join()}'
        '</body></html>';

    test('two different queries give different results', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        final String? tags = options.uri.queryParameters['tags'];
        if (tags == null) return _html(page('', [1, 2, 3]));
        if (tags == 'twilight') return _html(page('twilight', [10, 11]));
        if (tags == 'hentai') return _html(page('hentai', [20, 21]));
        return _html(page('', [1, 2, 3]));
      });
      final FanficClient client = FanficClient(dio: _dio(adapter));
      final FanficSearchPage twilight = await client.search(
        'twilight',
        sources: {furrySearchEngineSource},
      );
      final FanficSearchPage hentai = await client.search(
        'hentai',
        sources: {furrySearchEngineSource},
      );
      expect(twilight.results.map((result) => result.externalId), ['10', '11']);
      expect(hentai.results.map((result) => result.externalId), ['20', '21']);
      expect(
        adapter.requests
            .map((request) => request.uri.queryParameters['tags'])
            .whereType<String>(),
        containsAll(['twilight', 'hentai']),
      );
    });

    test('ignored query answering default list is rejected', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _html(page('', [1, 2, 3])),
      );
      final FanficClient client = FanficClient(dio: _dio(adapter));
      final FanficSearchPage result = await client.search(
        'twilight',
        sources: {furrySearchEngineSource},
      );
      expect(result.results, isEmpty);
      expect(result.errors[furrySearchEngineSource], contains('default list'));
    });
  });

  group('SoFurry fanfic metadata and auth', () {
    test('HTML card carries title, author and rating', () {
      const String html =
          '<html><body><div class="card">'
          '<a href="/s/abc123"><img src="https://x/cover.jpg" '
          'alt="Dragon Pal"></a>'
          '<h3>Dragon Pal</h3>'
          '<a href="/u/somewolf">somewolf</a>'
          '<span>Adult · Writing</span>'
          '</div></body></html>';
      final parsed = soFurryListPageFromHtml(html);
      expect(parsed.posts, hasLength(1));
      expect(parsed.posts.single.description, 'Dragon Pal');
      expect(parsed.posts.single.uploaderName, 'somewolf');
      expect(parsed.posts.single.rating.name, 'e');
      expect(parsed.posts.single.ext, 'txt');
    });

    test('PAT Bearer only to API, cookie only to web, import works', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        final String host = options.uri.host;
        if (host == 'api.sofurry.com') {
          return _json({'error': 'not found'}, status: 404);
        }
        if (options.uri.path.endsWith('.data')) {
          return _json({
            'id': 'abc123',
            'title': 'Dragon Pal',
            'rating': 20,
            'author': {'handle': 'somewolf', 'username': 'somewolf'},
            'content': [
              {'text': 'Once upon a time there was a dragon.'},
            ],
          });
        }
        return _html('<html><body>nope</body></html>');
      });
      final FanficClient client = FanficClient(
        dio: _dio(adapter),
        sessions: FanficSessions(
          soFurry: SoFurrySessionStore(
            headers: {
              soFurryUsernameHeader: 'okamiarata',
              soFurryPatHeader: 'test-pat',
              soFurryAuthMethodHeader: 'pat',
            },
          ),
          soFurryWebsiteCookie: 'session=test-cookie',
        ),
      );
      final FanficStory story = await client.fetchStory(
        'https://sofurry.com/s/abc123',
      );
      expect(story.title, 'Dragon Pal');
      expect(story.author, 'somewolf');
      for (final RequestOptions request in adapter.requests) {
        final Object? auth = request.headers['Authorization'];
        final Object? cookie = request.headers['Cookie'];
        if (request.uri.host == 'api.sofurry.com') {
          expect(cookie, isNull, reason: 'cookie leaked to API');
        } else {
          expect(auth, isNull, reason: 'Bearer leaked to web host');
        }
        expect(
          auth == null || cookie == null,
          isTrue,
          reason: 'credentials mixed in one request',
        );
      }
      expect(
        adapter.requests.any(
          (request) =>
              request.uri.host == 'sofurry.com' &&
              request.headers['Cookie'] == 'session=test-cookie',
        ),
        isTrue,
      );
    });

    test('PAT without website session gets actionable Adult error', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _json({'error': 'not found'}, status: 404),
      );
      final FanficClient client = FanficClient(
        dio: _dio(adapter),
        sessions: FanficSessions(
          soFurry: SoFurrySessionStore(
            headers: {
              soFurryUsernameHeader: 'okamiarata',
              soFurryPatHeader: 'test-pat',
              soFurryAuthMethodHeader: 'pat',
            },
          ),
        ),
      );
      await expectLater(
        client.fetchStory('https://sofurry.com/s/abc123'),
        throwsA(
          isA<FanficException>().having(
            (error) => error.message,
            'message',
            contains('Sign in on the website'),
          ),
        ),
      );
      // Bearer went to the API host only.
      for (final RequestOptions request in adapter.requests) {
        if (request.headers['Authorization'] != null) {
          expect(request.uri.host, 'api.sofurry.com');
        }
      }
    });
  });
}

Dio _dio(_FakeAdapter adapter) => Dio()..httpClientAdapter = adapter;

ResponseBody _html(String body) => ResponseBody.fromString(
  body,
  200,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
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
