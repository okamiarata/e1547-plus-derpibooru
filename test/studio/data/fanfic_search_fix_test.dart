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

    test('RSS journal link is kept with its exact URL', () {
      const String journal =
          'https://www.deviantart.com/jussonic/journal/'
          'MLP-fanmake-cast-lists-part-7-426390434';
      const String rss =
          '<rss><channel><item>'
          '<title>MLP fanmake cast lists part 7</title>'
          '<link>$journal</link>'
          '<description>A long journal entry with enough text '
          'to count as a readable literature result.</description>'
          '<media:category>literature</media:category>'
          '<media:rating>nonadult</media:rating>'
          '</item></channel></rss>';
      final List<FanficSearchResult> results = deviantArtSearchResultsFromRss(
        rss,
      );
      expect(results.single.url, journal);
      expect(results.single.externalId, '426390434');
      expect(results.single.author, 'jussonic');
      expect(parseDeviantArtDeviationUrl(journal), journal);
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

  group('DeviantArt literature import', () {
    test('plain shell without body still tries WebView reader', () async {
      final String body = List.filled(
        12,
        'The guard at the gate had asked the same question.',
      ).join(' ');
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.host == 'backend.deviantart.com') {
          return _json({
            'title': 'Something-Marshmallow',
            'author_name': 'archemistral',
            'author_url': 'https://www.deviantart.com/archemistral',
          });
        }
        return _html('<html><body>app shell</body></html>');
      });
      final WebsiteDocumentReader? previous = websiteDocumentReader;
      websiteDocumentReader = ({required host, required url}) async =>
          '<html><body><div class="legacy-journal"><p>$body</p>'
          '<p>Second paragraph.</p></div></body></html>';
      addTearDown(() => websiteDocumentReader = previous);
      final FanficStory story = await FanficClient(dio: _dio(adapter))
          .fetchStory(
            'https://www.deviantart.com/archemistral/art/'
            'Something-Marshmallow-1410480987',
          );
      expect(story.hasChapterText, isTrue);
      expect(story.contentNote, isNull);
    });

    test('metadata-only note carries safe route diagnostic', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.host == 'backend.deviantart.com') {
          return _json({
            'title': 'Something-Marshmallow',
            'author_name': 'archemistral',
          });
        }
        return _html('<html><body>app shell</body></html>');
      });
      final WebsiteDocumentReader? previous = websiteDocumentReader;
      websiteDocumentReader = null;
      addTearDown(() => websiteDocumentReader = previous);
      final FanficStory story = await FanficClient(dio: _dio(adapter))
          .fetchStory(
            'https://www.deviantart.com/archemistral/art/'
            'Something-Marshmallow-1410480987',
          );
      expect(story.hasChapterText, isFalse);
      expect(story.contentNote, contains('Diagnostic: session=no'));
      expect(story.contentNote, contains('page-http=no-body'));
      expect(story.contentNote, contains('page-webview=unavailable'));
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
      // Cover JPG stays JPG in Gallery; Writing search
      // includes it because category=writing proves kind.
      expect(parsed.posts.single.ext, 'jpg');
    });

    test('Writing search uses browse q/category/page/max_rating', () async {
      nsfwHiddenSwitch.value = true;
      addTearDown(() => nsfwHiddenSwitch.value = false);
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.path == '/browse') {
          return _html(
            '<html><body>'
            '<div class="card"><a href="/s/story1">'
            '<img src="https://x/story1.jpg" alt="Yiff Tale"></a>'
            '<h3>Yiff Tale</h3><a href="/u/somewolf">somewolf</a>'
            '<span>Clean</span></div>'
            '<div class="card story"><a href="/s/story2">Second Tale</a>'
            '<a href="/u/otherwolf">otherwolf</a><span>Adult</span></div>'
            '<div class="card"><a href="/s/clip1">'
            '<img src="https://x/clip1.gif" alt="Clip"></a></div>'
            '<a rel="next" href="/browse?q=Yiff&category=writing&page=3">Next</a>'
            '</body></html>',
          );
        }
        if (options.uri.path == '/s/story1.data') {
          return _json({
            'id': 'story1',
            'title': 'Yiff Tale',
            'rating': 0,
            'author': {'handle': 'somewolf', 'username': 'somewolf'},
            'content': [
              {'text': 'Once upon a time.'},
            ],
          });
        }
        return _html('<html><body>nope</body></html>');
      });
      final FanficClient client = FanficClient(dio: _dio(adapter));

      final FanficSearchPage page = await client.search(
        'Yiff',
        sources: {soFurrySource},
        page: 2,
      );

      expect(page.errors, isEmpty);
      expect(page.hasMore, isTrue);
      expect(page.results.map((result) => result.externalId), [
        'story1',
        'story2',
      ]);
      expect(page.results.first.title, 'Yiff Tale');
      expect(page.results.first.author, 'somewolf');
      expect(page.results.first.coverUrl, 'https://x/story1.jpg');
      expect(page.results.first.url, 'https://sofurry.com/s/story1');
      final RequestOptions request = adapter.requests.first;
      expect(request.uri.path, '/browse');
      expect(request.uri.queryParameters, {
        'q': 'Yiff',
        'category': 'writing',
        'page': '2',
        'max_rating': '0',
      });

      // Preview/import uses the same result URL.
      final FanficStory preview = await client.fetchStory(
        page.results.first.url,
      );
      expect(preview.title, 'Yiff Tale');
      expect(preview.hasChapterText, isTrue);

      nsfwHiddenSwitch.value = false;
      await client.search('Yiff', sources: {soFurrySource});
      expect(adapter.requests.last.uri.queryParameters['max_rating'], '20');
      expect(adapter.requests.last.uri.queryParameters['page'], '1');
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
  group('story search routes (Okami 2026-12-11)', () {
    DeviantArtSessionStore daStore() => DeviantArtSessionStore(
      headers: {
        deviantArtUsernameHeader: 'OkamiArata',
        deviantArtAccessTokenHeader: 'test-access',
        deviantArtRefreshTokenHeader: 'test-refresh',
        deviantArtExpiresAtHeader: DateTime.now()
            .add(const Duration(hours: 1))
            .toUtc()
            .toIso8601String(),
      },
    );

    test('DA signed: popular empty falls to newest literature', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        final String path = options.uri.path;
        if (path.endsWith('/browse/popular')) {
          return _json({'results': <Object?>[], 'has_more': false});
        }
        if (path.endsWith('/browse/newest')) {
          expect(options.uri.queryParameters['q'], 'twilight');
          expect(options.uri.queryParameters['category_path'], 'literature');
          return _json({
            'results': [
              {
                'deviationid': 'uuid-7',
                'url': 'https://www.deviantart.com/author/art/Tale-7',
                'title': 'Twilight Tale',
                'category_path': 'literature/fan-fiction',
                'author': {'username': 'author'},
              },
            ],
            'has_more': false,
          });
        }
        return _html('<rss><channel></channel></rss>');
      });
      final FanficClient client = FanficClient(
        dio: _dio(adapter),
        sessions: FanficSessions(deviantArt: daStore()),
      );
      final FanficSearchPage page = await client.search(
        'twilight',
        sources: {deviantArtSource},
      );
      expect(page.errors, isEmpty);
      expect(page.results.single.externalId, '7');
    });

    test('DA signed empty never asks to sign in again', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.path.contains('/browse/')) {
          return _json({'results': <Object?>[], 'has_more': false});
        }
        return _html('<rss><channel></channel></rss>');
      });
      final FanficClient client = FanficClient(
        dio: _dio(adapter),
        sessions: FanficSessions(deviantArt: daStore()),
      );
      final FanficSearchPage page = await client.search(
        'twilight',
        sources: {deviantArtSource},
      );
      expect(page.results, isEmpty);
      expect(page.errors[deviantArtSource], contains('saved'));
      expect(page.errors[deviantArtSource], isNot(contains('sign in')));
      // The RSS walk uses the Gallery Reading routes.
      final List<String> rssQueries = adapter.requests
          .where((r) => r.uri.path.endsWith('/rss.xml'))
          .map((r) => r.uri.queryParameters['q'] ?? '')
          .toList();
      expect(rssQueries.any((q) => q.contains('twilight literature')), isTrue);
      expect(rssQueries.any((q) => q.contains('twilight journal')), isTrue);
    });

    test('DA RSS category label / document medium count', () {
      const String rss =
          '<rss><channel>'
          '<item><title>Label Tale</title>'
          '<link>https://www.deviantart.com/author/art/Tale-11</link>'
          '<description>short</description>'
          '<media:category label="Literature"></media:category>'
          '<media:content url="https://x/cover.jpg" medium="image"/>'
          '</item>'
          '<item><title>Document Tale</title>'
          '<link>https://www.deviantart.com/author/art/Tale-12</link>'
          '<description>short</description>'
          '<media:content url="https://x/doc" medium="document"/>'
          '</item>'
          '</channel></rss>';
      expect(deviantArtSearchResultsFromRss(rss).map((r) => r.externalId), [
        '11',
        '12',
      ]);
    });

    test('Fimfiction HAR route, card parser and cursor page', () async {
      String card(int id) =>
          '<article class="story_container" data-story="$id">'
          '<div class="story_container__story_image">'
          '<img data-src="https://cdn-img.fimfiction.net/story/x-$id-medium" class="lazy-img"></div>'
          '<a class="story_name" href="/story/$id/slug-$id">Story $id</a>'
          '<div class="author">by <a href="/user/9/Author$id">Author$id</a></div>'
          '<div class="description story-description">About $id</div>'
          '</article>';
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.queryParameters.containsKey('after')) {
          return _html('<html><body>${card(12)}</body></html>');
        }
        return _html(
          '<html><body>${card(10)}${card(11)}'
          '<a href="/stories?order=relevance&q=twilight&after=1796167200&id=11">Next</a>'
          '</body></html>',
        );
      });
      final FanficClient client = FanficClient(dio: _dio(adapter));
      final FanficSearchPage first = await client.search(
        'twilight',
        sources: {fimfictionSource},
      );
      expect(first.errors, isEmpty);
      expect(first.results.map((r) => r.externalId), ['10', '11']);
      expect(first.results.first.author, 'Author10');
      expect(first.results.first.synopsis, 'About 10');
      expect(
        first.results.first.coverUrl,
        'https://cdn-img.fimfiction.net/story/x-10-medium',
      );
      expect(first.hasMore, isTrue);
      final Uri sent = adapter.requests.first.uri;
      expect(sent.path, '/stories');
      expect(sent.queryParameters['order'], 'latest');
      expect(sent.queryParameters['q'], 'twilight');
      final FanficSearchPage second = await client.search(
        'twilight',
        sources: {fimfictionSource},
        page: 2,
      );
      expect(second.results.map((r) => r.externalId), ['12']);
      expect(second.hasMore, isFalse);
    });

    test('Fimfiction challenge page retries relevance, never empty', () async {
      // Phone 2026-12-11: "twilight sparkle" said "No fanfics
      // found" with no error — a challenge/shell page parsed
      // to zero cards. It must retry the HAR order=latest
      // navigation and surface results or a legible error.
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.queryParameters['order'] == 'relevance') {
          return _html(
            '<html><body><form id="browse_form"></form>'
            '<article class="story_container" data-story="77">'
            '<a class="story_name" href="/story/77/x">Twilight Tale</a>'
            '</article></body></html>',
          );
        }
        return _html(
          '<html><head><title>Just a moment...</title></head>'
          '<body>Verify you are human</body></html>',
        );
      });
      final FanficClient client = FanficClient(dio: _dio(adapter));
      final FanficSearchPage page = await client.search(
        'twilight sparkle',
        sources: {fimfictionSource},
      );
      expect(page.errors, isEmpty);
      expect(page.results.map((r) => r.externalId), ['77']);
      expect(adapter.requests.map((r) => r.uri.queryParameters['order']), [
        'latest',
        'relevance',
      ]);
      expect(adapter.requests.first.headers['sec-fetch-mode'], 'navigate');
      expect(htmlIsBotChallenge('<title>Just a moment...</title>'), isTrue);
      expect(
        fimfictionSearchPageLooksValid('<form id="browse_form"></form>'),
        isTrue,
      );
      expect(fimfictionSearchPageLooksValid('<html></html>'), isFalse);
    });

    test('Fimfiction unrecognised page is an error, not empty', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _html('<html><body>shell</body></html>'),
      );
      final FanficClient client = FanficClient(dio: _dio(adapter));
      final FanficSearchPage page = await client.search(
        'twilight sparkle',
        sources: {fimfictionSource},
      );
      expect(page.results, isEmpty);
      expect(page.errors[fimfictionSource], contains('did not answer'));
    });

    test('Fimfiction search resolves via WebView past challenge', () async {
      // Phone 2026-12-12: Dio walled, WebView read the
      // challenge page itself. The reader now waits the
      // challenge out; search must parse the real cards.
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _html(
          '<html><head><title>Just a moment...</title></head>'
          '<body>Verify you are human</body></html>',
        ),
      );
      final WebsiteDocumentReader? previous = websiteDocumentReader;
      int reads = 0;
      // §106: the reader polls past the challenge inside
      // the WebView and returns the real page in one
      // bounded read; search must not stack a second
      // reader attempt plus an order retry on top.
      websiteDocumentReader = ({required host, required url}) async {
        reads++;
        return '<html><body><form id="browse_form"></form>'
            '<article class="story_container" data-story="88">'
            '<a class="story_name" href="/story/88/x">Twilight Web</a>'
            '</article></body></html>';
      };
      addTearDown(() => websiteDocumentReader = previous);
      final FanficSearchPage page = await FanficClient(
        dio: _dio(adapter),
      ).search('twilight', sources: {fimfictionSource});
      expect(page.errors, isEmpty);
      expect(page.results.map((r) => r.externalId), ['88']);
      expect(reads, 1);
    });

    test('Fimfiction WebView challenge error says exactly that', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _html(
          '<html><head><title>Just a moment...</title></head>'
          '<body>Verify you are human</body></html>',
        ),
      );
      final WebsiteDocumentReader? previous = websiteDocumentReader;
      int reads = 0;
      websiteDocumentReader = ({required host, required url}) async {
        reads++;
        return '<html><head><title>Just a moment...</title></head>'
            '<body>challenge-platform</body></html>';
      };
      addTearDown(() => websiteDocumentReader = previous);
      final FanficSearchPage page = await FanficClient(
        dio: _dio(adapter),
      ).search('love', sources: {fimfictionSource});
      expect(page.results, isEmpty);
      expect(page.errors[fimfictionSource], contains('in-app browser too'));
      // Bounded (§106): one WebView read, no order retry
      // against the same wall, no infinite spinner.
      expect(reads, 1);
      expect(adapter.requests, hasLength(1));
    });

    test('WildDream answered empty index is empty, not an error', () async {
      // Phone 2026-12-11: keyword search is verbatim (tags
      // mostly Chinese); an index that answers with no
      // article cards is an honest empty.
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _html(
          '<html><head><title>WildDream</title></head><body>'
          '<div id="footer"><a href="/journal/view/4">'
          'Wilddream Platform</a></div></body></html>',
        ),
      );
      final FanficClient client = FanficClient(dio: _dio(adapter));
      final FanficSearchPage page = await client.search(
        'twilight sparkle',
        sources: {wildDreamSource},
      );
      expect(page.errors, isEmpty);
      expect(page.results, isEmpty);
      // HAR exact search form first: no typeid.
      expect(adapter.requests.first.uri.path, '/Art/index/index');
      expect(
        adapter.requests.first.uri.queryParameters.containsKey('typeid'),
        isFalse,
      );
    });

    test('WildDream article search HAR keyword index with session', () async {
      String page(List<int> ids) =>
          '<html><head><title>WildDream</title></head><body>'
          '${ids.map((id) => '<a href="/journal/view/$id" title="Article $id"></a>').join()}'
          '<a href="/art/index/index?typeid=2&page=2">Next page</a>'
          '</body></html>';
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.queryParameters['keyword'] == 'twilight') {
          return _html(page([526, 527]));
        }
        return _html(page([1, 2]));
      });
      final FanficClient client = FanficClient(
        dio: _dio(adapter),
        sessions: const FanficSessions(
          wildDreamHeaders: {'cookie': 'wd_session=abc'},
        ),
      );
      final FanficSearchPage result = await client.search(
        'twilight',
        sources: {wildDreamSource},
      );
      expect(result.errors, isEmpty);
      expect(result.results.map((r) => r.externalId), ['526', '527']);
      expect(result.hasMore, isTrue);
      final RequestOptions sent = adapter.requests.first;
      expect(sent.uri.path, '/Art/index/index');
      expect(sent.uri.queryParameters['keyword'], 'twilight');
      expect(sent.uri.queryParameters.containsKey('typeid'), isFalse);
      // Saved Gallery session travels to www only.
      expect(sent.headers['cookie'], 'wd_session=abc');
    });
  });
  group('tag search (Okami 2026-12-12)', () {
    test('query translates per source, tags not only title', () {
      expect(
        fanficSearchQueryForSource(fimfictionSource, 'tag:twilight_sparkle'),
        '#twilight-sparkle',
      );
      expect(fanficSearchQueryForSource(fimfictionSource, 'furry'), 'furry');
      expect(
        fanficSearchQueryForSource(deviantArtSource, 'tag:furry author:fox'),
        'furry user:fox',
      );
      expect(
        fanficSearchQueryForSource(soFurrySource, 'tag:anthro_characters'),
        'anthro characters',
      );
      expect(
        fanficSearchQueryForSource(furAffinitySource, 'tag:furry author:fox'),
        'furry uploader:fox',
      );
      expect(fanficSearchQueryForSource(wildDreamSource, 'tag:furry'), 'furry');
      expect(
        fanficSearchQueryForSource(furrySearchEngineSource, 'tag:furry'),
        'tag:furry',
      );
    });

    test('Fimfiction card carries tags and rating', () {
      const String html =
          '<article class="story_container" data-story="5">'
          '<a class="content-rating-adult" href="/stories?content_rating=3">A</a>'
          '<a class="story_name" href="/story/5/x">Furry Tale</a>'
          '<div class="author">by <a href="/user/9/Fox">Fox</a></div>'
          '<a href="/tag/furry">Furry</a>'
          '<a href="/tag/comedy">Comedy</a>'
          '</article>';
      final FanficSearchResult result = fimfictionSearchResultsFromHtml(
        html,
      ).single;
      expect(result.tags, ['furry', 'comedy']);
      expect(result.rating, 'Adult');
      expect(result.nsfw, isTrue);
    });

    test('DeviantArt RSS keywords ride as tags', () {
      const String rss =
          '<rss><channel><item><title>Tale</title>'
          '<link>https://www.deviantart.com/fox/art/Tale-3</link>'
          '<description>A long enough text excerpt for literature.</description>'
          '<media:category>literature</media:category>'
          '<media:rating>adult</media:rating>'
          '<media:keywords>furry, dragon</media:keywords>'
          '</item></channel></rss>';
      expect(deviantArtSearchResultsFromRss(rss).single.tags, [
        'furry',
        'dragon',
      ]);
    });

    test('prohibited sexual-minor results never surface, safe stays', () async {
      String card(int id, String rating, String tag) =>
          '<article class="story_container" data-story="$id">'
          '<a class="content-rating-$rating" href="/stories">R</a>'
          '<a class="story_name" href="/story/$id/x">Story $id</a>'
          '<a href="/tag/$tag">$tag</a></article>';
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _html(
          '<html><body><form id="browse_form"></form>'
          '${card(1, 'adult', 'underage')}'
          '${card(2, 'everyone', 'child')}'
          '${card(3, 'adult', 'furry')}'
          '</body></html>',
        ),
      );
      final FanficSearchPage page = await FanficClient(
        dio: _dio(adapter),
      ).search('furry', sources: {fimfictionSource});
      expect(page.results.map((r) => r.externalId), ['2', '3']);
    });

    test('WildDream tag:furry sends keyword furry with session', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _html(
          '<html><head><title>WildDream</title></head><body>'
          '<div><a href="/journal/view/9" title="Furry Article"></a>'
          '<a href="/user/haskwolf">Haskwolf</a>'
          '<a href="/Art/index/index?keyword=furry">furry</a></div>'
          '</body></html>',
        ),
      );
      final FanficClient client = FanficClient(
        dio: _dio(adapter),
        sessions: const FanficSessions(
          wildDreamHeaders: {'cookie': 'wd_session=abc'},
        ),
      );
      final FanficSearchPage page = await client.search(
        'tag:furry',
        sources: {wildDreamSource},
      );
      expect(page.results.single.title, 'Furry Article');
      expect(page.results.single.author, 'haskwolf');
      expect(page.results.single.tags, ['furry']);
      expect(adapter.requests.first.uri.queryParameters['keyword'], 'furry');
      expect(adapter.requests.first.headers['cookie'], 'wd_session=abc');
    });

    test('MLP Fictions tag search is honest, author works', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _html(
          '<a href="/story/123/symbiose">Symbiose Par QuietOne '
          '5 567 mots Ro NS Symbiose</a>',
        ),
      );
      final FanficClient client = FanficClient(dio: _dio(adapter));
      final FanficSearchPage tagged = await client.search(
        'tag:furry',
        sources: {mlpFictionsSource},
      );
      expect(tagged.results, isEmpty);
      expect(tagged.errors[mlpFictionsSource], contains('not tags'));
      final FanficSearchPage byAuthor = await client.search(
        'author:quiet_one',
        sources: {mlpFictionsSource},
      );
      expect(byAuthor.results.single.title, 'Symbiose');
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
