import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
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
}
