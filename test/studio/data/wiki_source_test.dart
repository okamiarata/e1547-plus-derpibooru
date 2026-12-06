import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/wiki/wiki.dart' as e621;
import 'package:flutter_test/flutter_test.dart';

/// Part C data tests: the per-source wiki mapping
/// ([resolveTagWikiArticle]).
///
/// - e621 / blep.art → the e621 wiki, by tag name.
/// - Philomena hosts → the tag description from the Philomena
///   API (`TagClient.philomenaTagInfo`) — the API DOES expose
///   tag descriptions, so no wiki search is needed there.
/// - Other hosts / a tag with no Philomena info → the WikiFur +
///   Wikipedia fallback search scoped to the tag.
void main() {
  Map<String, dynamic> loadJson(String name) =>
      jsonDecode(
            File('test/studio/data/fixtures/feeds/$name').readAsStringSync(),
          )
          as Map<String, dynamic>;

  /// A scripted e621 wiki client answering `page()` with
  /// [pages].
  e621.WikiClient scriptedE621Client(List<Map<String, dynamic>> pages) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://e621.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: pages),
          );
        },
      ),
    );
    return e621.WikiClient(dio: dio);
  }

  /// A scripted Philomena tag client answering the tag search
  /// with [tags].
  TagClient scriptedPhilomenaClient(List<Map<String, dynamic>> tags) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://derpibooru.org'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'tags': tags},
            ),
          );
        },
      ),
    );
    return TagClient(dio: dio);
  }

  /// A scripted MediaWiki client: search answers from
  /// `wikifur-search.json`, parse from `wikifur-parse.json`.
  WikiClient scriptedWikiClient() {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final String action =
              options.queryParameters['action'] as String? ?? '';
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: action == 'parse'
                  ? loadJson('wikifur-parse.json')
                  : loadJson('wikifur-search.json'),
            ),
          );
        },
      ),
    );
    return WikiClient(dio: dio);
  }

  const Map<String, dynamic> philomenaTag = {
    'id': 42,
    'name': 'twilight sparkle',
    'slug': 'twilight_sparkle',
    'description': 'Twilight Sparkle is a unicorn pony.',
    'short_description': 'A unicorn pony.',
    'images': 100,
    'category': 'character',
    'namespace': null,
    'name_in_namespace': null,
  };

  test('e621 host resolves through the e621 wiki by tag name', () async {
    final Object? decoded = jsonDecode(
      File(
        'test/studio/data/fixtures/feeds/e621-wiki-mammal.json',
      ).readAsStringSync(),
    );
    final WikiArticle? article = await resolveTagWikiArticle(
      host: 'https://e621.net',
      tag: 'mammal',
      tagClient: scriptedPhilomenaClient(const []),
      e621Client: scriptedE621Client(
        (decoded! as List).cast<Map<String, dynamic>>(),
      ),
    );
    expect(article, isNotNull);
    expect(article!.title, 'mammal');
    expect(article.wikiName, 'e621 Wiki');
    expect(article.articleUrl, 'https://e621.net/wiki_pages/mammal');
  });

  test('blep.art also resolves through the e621 wiki', () async {
    final WikiArticle? article = await resolveTagWikiArticle(
      host: 'https://blep.art',
      tag: 'wolf',
      tagClient: scriptedPhilomenaClient(const []),
      e621Client: scriptedE621Client([
        {
          'id': 1001,
          'title': 'wolf',
          'body': 'The wolf page.',
          'created_at': '2010-03-29T10:52:15.489-04:00',
        },
      ]),
    );
    expect(article?.title, 'wolf');
  });

  test('e621 host with no wiki page returns null', () async {
    final WikiArticle? article = await resolveTagWikiArticle(
      host: 'https://e621.net',
      tag: 'no_such_tag',
      tagClient: scriptedPhilomenaClient(const []),
      e621Client: scriptedE621Client(const []),
    );
    expect(article, isNull);
  });

  test('Philomena host uses the tag description, not a wiki search', () async {
    final WikiArticle? article = await resolveTagWikiArticle(
      host: 'https://derpibooru.org',
      tag: 'twilight sparkle',
      tagClient: scriptedPhilomenaClient([philomenaTag]),
      wikiClient: scriptedWikiClient(),
    );
    expect(article, isNotNull);
    expect(article!.title, 'twilight sparkle');
    expect(article.wikiName, 'derpibooru.org');
    expect(article.articleUrl, 'https://derpibooru.org/tags/twilight_sparkle');
    expect(
      article.blocks
          .where((block) => block.type == JournalBlockType.text)
          .map((block) => block.text),
      contains('Twilight Sparkle is a unicorn pony.'),
    );
  });

  test(
    'Philomena host falls back to WikiFur when the tag has no info',
    () async {
      final WikiArticle? article = await resolveTagWikiArticle(
        host: 'https://derpibooru.org',
        tag: 'wolf',
        tagClient: scriptedPhilomenaClient(const []),
        wikiClient: scriptedWikiClient(),
      );
      expect(article, isNotNull);
      expect(article!.wikiName, 'WikiFur (English)');
      // The search hit is 'Caliber Wolf'; the parse fixture's
      // title is 'Wolf' (the article the fetch returns).
      expect(article.title, 'Wolf');
    },
  );

  test('an unknown host falls back to the WikiFur search', () async {
    final WikiArticle? article = await resolveTagWikiArticle(
      host: 'https://example.com',
      tag: 'wolf',
      tagClient: scriptedPhilomenaClient(const []),
      wikiClient: scriptedWikiClient(),
    );
    expect(article, isNotNull);
    expect(article!.wikiName, 'WikiFur (English)');
  });

  test('no wiki anywhere returns null', () async {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'query': <String, dynamic>{}},
            ),
          );
        },
      ),
    );
    final WikiArticle? article = await resolveTagWikiArticle(
      host: 'https://example.com',
      tag: 'no_such_tag',
      tagClient: scriptedPhilomenaClient(const []),
      wikiClient: WikiClient(dio: dio),
    );
    expect(article, isNull);
  });

  Map<String, dynamic> e621PostJson(int id) => {
    'id': id,
    'files': {
      'original': {
        'url': 'https://static1.e621.net/data/$id.png',
        'width': 1000,
        'height': 800,
      },
      'sample': {'jpg': 'https://static1.e621.net/data/sample/$id.jpg'},
      'preview': {'jpg': 'https://static1.e621.net/data/preview/$id.jpg'},
      'meta': {'has_sample': true, 'ext': 'png', 'size': 123456},
      'video': <String, dynamic>{},
    },
    'tags': {
      'general': ['intersex'],
      'species': <String>[],
      'character': <String>[],
      'copyright': <String>[],
      'artist': <String>[],
      'invalid': <String>[],
      'lore': <String>[],
      'meta': <String>[],
    },
    'uploader_id': 42,
    'uploader_name': 'okamiarata',
    'created_at': '2026-01-01T00:00:00.000-05:00',
    'updated_at': '2026-01-01T00:00:00.000-05:00',
    'stats': {
      'score': {'total': 5},
      'vote': null,
      'fav_count': 3,
      'is_favorited': false,
      'comment_count': 2,
    },
    'flags': {'deleted': false},
    'rating': 'e',
    'description': '',
    'sources': <String>[],
    'pools': <int>[],
    'relationships': {'parent_id': null, 'children': <int>[]},
    'has': {'children': false, 'active_children': false},
  };

  test('intersex search excerpt is clean and keeps example ids', () {
    final WikiSite site = galleryWikiSites.first;
    final List<WikiSearchResult> results = parseE621WikiSearchJson([
      {
        'title': 'intersex',
        'body':
            'thumb #1196306 thumb #1991977 thumb #2492756 '
            'thumb #2601958\n\nThis tag is appropriate for a character '
            'who is neither strictly male nor strictly female.',
      },
    ], site);
    expect(results.single.examplePostIds, [1196306, 1991977, 2492756, 2601958]);
    expect(results.single.summary, startsWith('This tag is appropriate'));
    expect(results.single.summary, isNot(contains('thumb #')));
  });

  test('example sections keep order, cover first and dedupe recent', () async {
    final List<Uri> requests = [];
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options.uri);
          final String tags = options.queryParameters['tags'] as String;
          final List<int> ids = tags.startsWith('id:')
              ? [1991977, 1196306]
              : [1196306, 3000000];
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ids.map(e621PostJson).toList(),
            ),
          );
        },
      ),
    );
    final sections = await fetchWikiPostSections(
      sourceKind: 'e621',
      sourceHost: 'e621.net',
      examplePostIds: const [1196306, 1991977],
      tag: 'intersex',
      dio: dio,
    );
    expect(sections.examples.map((Post post) => post.id), [1196306, 1991977]);
    expect(sections.recent.map((Post post) => post.id), [3000000]);
    expect(
      wikiCoverUrlFromPosts([...sections.examples, ...sections.recent]),
      'https://static1.e621.net/data/sample/1196306.jpg',
    );
    expect(requests, hasLength(2));
    expect(requests.first.queryParameters['v2'], 'true');
    expect(requests.first.queryParameters['mode'], 'extended');
  });

  test('stored wiki article keeps example ids and cover', () {
    const WikiArticle article = WikiArticle(
      title: 'intersex',
      wikiName: 'e621 Wiki',
      articleUrl: 'https://e621.net/wiki_pages/intersex',
      blocks: [
        JournalBlock(type: JournalBlockType.text, data: {'text': 'About'}),
      ],
      sourceKind: 'e621',
      tag: 'intersex',
      sourceHost: 'e621.net',
      examplePostIds: [1196306],
      coverImageUrl: 'https://static1.e621.net/data/sample/1196306.jpg',
    );
    final WikiArticle? decoded = wikiArticleFromStoredContent(
      wikiArticleToStoredJson(article),
      fallbackTitle: 'x',
      fallbackWikiName: 'x',
      fallbackArticleUrl: 'x',
    );
    expect(decoded?.examplePostIds, [1196306]);
    expect(decoded?.headerImageUrl, article.coverImageUrl);
    expect(decoded?.excerpt, 'About');
  });
}
