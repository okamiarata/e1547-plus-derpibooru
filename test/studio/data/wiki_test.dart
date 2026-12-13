import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wiki search tests.
///
/// Fixtures in `test/studio/data/fixtures/feeds/` are the shapes
/// of the live responses verified 2026-12-04:
/// - `wikifur-search.json`: `en.wikifur.com/w/api.php?action=
///   query&generator=search&gsrsearch=wolf&prop=extracts|info`
///   — plain-text extracts, full URLs, search order via `index`.
/// - `fandom-search.json`: the same call on
///   `mlp.fandom.com/api.php` — Fandom warns that `extracts`
///   is an unrecognized prop and returns the pages without
///   extracts, so results carry title + link but no summary.
void main() {
  Map<String, dynamic> loadJson(String name) =>
      jsonDecode(
            File('test/studio/data/fixtures/feeds/$name').readAsStringSync(),
          )
          as Map<String, dynamic>;

  const WikiSite wikifurEn = WikiSite(
    id: 'wikifur-en',
    name: 'WikiFur (English)',
    apiUrl: 'https://en.wikifur.com/w/api.php',
    articleUrl: 'https://en.wikifur.com/wiki/',
  );
  const WikiSite mlpFandom = WikiSite(
    id: 'mlp-fandom',
    name: 'MLP Wiki (Fandom)',
    apiUrl: 'https://mlp.fandom.com/api.php',
    articleUrl: 'https://mlp.fandom.com/wiki/',
    supportsExtracts: false,
  );

  group('wikiSites', () {
    test('lists built-in MediaWiki sources without duplicating MLP', () {
      expect(wikiSites.map((wiki) => wiki.id), [
        'wikifur-en',
        'wikifur-es',
        'mlp-fandom',
        'wikipedia-en',
        'wikipedia-es',
        'equestripedia',
        'therian-fandom',
        'bronies-fandom',
        'fanlore',
      ]);
      final Map<String, WikiSite> byId = {
        for (final WikiSite site in wikiSites) site.id: site,
      };
      expect(byId['mlp-fandom']!.supportsExtracts, isFalse);
      expect(
        byId['equestripedia']!.apiUrl,
        'https://equestripedia.org/w/api.php',
      );
      expect(
        byId['equestripedia']!.articleUrl,
        'https://equestripedia.org/wiki/',
      );
      expect(byId['therian-fandom']!.name, 'Therian Wiki (Fandom)');
      expect(byId['therian-fandom']!.supportsExtracts, isFalse);
      expect(byId['bronies-fandom']!.supportsExtracts, isFalse);
      // §214 Fanlore: MediaWiki under /w, no TextExtracts.
      expect(byId['fanlore']!.name, 'Fanlore');
      expect(byId['fanlore']!.apiUrl, 'https://fanlore.org/w/api.php');
      expect(byId['fanlore']!.articleUrl, 'https://fanlore.org/wiki/');
      expect(byId['fanlore']!.supportsExtracts, isFalse);
      expect(
        byId['fanlore']!.articleLink('Main Page'),
        'https://fanlore.org/wiki/Main_Page',
      );
    });

    test('articleLink builds the article URL from a title', () {
      expect(
        wikifurEn.articleLink('Caliber Wolf'),
        'https://en.wikifur.com/wiki/Caliber_Wolf',
      );
    });
  });

  group('parseWikiSearchJson', () {
    test('WikiFur: extracts, full URLs, search order by index', () {
      final List<WikiSearchResult> results = parseWikiSearchJson(
        loadJson('wikifur-search.json'),
        wikifurEn,
      );
      expect(results.length, 2);
      // index 1 first, even though the JSON map lists it second.
      expect(results[0].title, 'Caliber Wolf');
      expect(
        results[0].summary,
        'Caliber Wolf is a furry whose fursona is a wolf.',
      );
      expect(results[0].url, 'https://en.wikifur.com/wiki/Caliber_Wolf');
      expect(results[0].wiki, wikifurEn);
      // A redirect page has an empty extract but still links.
      expect(results[1].title, 'Sparkie The Wolf');
      expect(results[1].summary, isEmpty);
      expect(results[1].url, 'https://en.wikifur.com/wiki/Sparkie_The_Wolf');
    });

    test('Fandom: no extracts, titles + links only', () {
      final List<WikiSearchResult> results = parseWikiSearchJson(
        loadJson('fandom-search.json'),
        mlpFandom,
      );
      expect(results.length, 2);
      expect(results[0].title, 'Twilight Sparkle');
      expect(results[0].summary, isEmpty);
      expect(results[0].url, 'https://mlp.fandom.com/wiki/Twilight_Sparkle');
      expect(results[1].title, 'Princess Twilight Sparkle - Part 1');
      expect(results[1].summary, isEmpty);
    });

    test('redirect destinations are deduped and thumbnails parsed', () {
      final List<WikiSearchResult> results = parseWikiSearchJson({
        'query': {
          'redirects': [
            {'from': 'Club Yiff', 'to': 'Club Fur'},
          ],
          'pages': {
            '1': {
              'title': 'Club Fur',
              'index': 1,
              'fullurl': 'https://en.wikifur.com/wiki/Club_Fur',
              'extract': 'Club Fur.',
              'thumbnail': {'source': 'https://example.com/club.jpg'},
            },
            '2': {
              'title': 'Club Fur',
              'index': 2,
              'fullurl': 'https://en.wikifur.com/wiki/Club_Fur',
              'extract': 'Duplicate.',
            },
          },
        },
      }, wikifurEn);
      expect(results.length, 1);
      expect(results.single.title, 'Club Fur');
      expect(results.single.imageUrl, 'https://example.com/club.jpg');
    });

    test('a response without pages is an empty result, not an error', () {
      expect(parseWikiSearchJson({'batchcomplete': ''}, wikifurEn), isEmpty);
      expect(parseWikiSearchJson({}, wikifurEn), isEmpty);
    });

    test('a missing fullurl falls back to the article link', () {
      final List<WikiSearchResult> results = parseWikiSearchJson({
        'query': {
          'pages': {
            '1': {'title': 'Some Page', 'index': 0, 'extract': 'Hi.'},
          },
        },
      }, wikifurEn);
      expect(results.single.url, 'https://en.wikifur.com/wiki/Some_Page');
    });
  });

  group('WikiClient', () {
    Dio stubDio(Map<String, dynamic> json) {
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              data: json,
              statusCode: 200,
            ),
          ),
        ),
      );
      return dio;
    }

    test('search returns parsed results from the API JSON', () async {
      final WikiClient client = WikiClient(
        dio: stubDio(loadJson('wikifur-search.json')),
      );
      final List<WikiSearchResult> results = await client.search(
        wikifurEn,
        'wolf',
      );
      expect(results.map((result) => result.title), [
        'Caliber Wolf',
        'Sparkie The Wolf',
      ]);
    });

    test('an empty query never hits the network', () async {
      bool requested = false;
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requested = true;
            handler.next(options);
          },
        ),
      );
      final WikiClient client = WikiClient(dio: dio);
      expect(await client.search(wikifurEn, '   '), isEmpty);
      expect(requested, isFalse);
    });

    test('a network failure becomes a readable WikiSearchException', () async {
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
            ),
          ),
        ),
      );
      final WikiClient client = WikiClient(dio: dio);
      await expectLater(
        client.search(wikifurEn, 'wolf'),
        throwsA(
          isA<WikiSearchException>().having(
            (error) => error.message,
            'message',
            contains('WikiFur (English)'),
          ),
        ),
      );
    });
  });
}
