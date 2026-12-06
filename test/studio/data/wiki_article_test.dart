import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Part C data tests: the MediaWiki article fetch
/// (`action=parse`) and the HTML → journal-blocks converter.
///
/// Fixtures in `test/studio/data/fixtures/feeds/`:
/// - `wikifur-parse.json`: a `parse` response shaped on the
///   live MediaWiki API — an infobox table (skipped), headings,
///   paragraphs with links and a footnote marker, a content
///   image, a logo image inside a thumb div (chrome — dropped),
///   nested lists, a numbered list, a table with `<th>` header
///   cells, and a paragraph that is only one link.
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

  WikiClient scriptedClient(Map<String, dynamic> Function() answer) {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: answer()),
          );
        },
      ),
    );
    return WikiClient(dio: dio);
  }

  group('wikiArticleBlocksFromHtml', () {
    late List<JournalBlock> blocks;

    setUp(() {
      blocks = wikiArticleBlocksFromParseJson(loadJson('wikifur-parse.json'));
    });

    test('headings become heading blocks with the tag level', () {
      final List<JournalBlock> headings = blocks
          .where((block) => block.type == JournalBlockType.heading)
          .toList();
      expect(headings.length, 2);
      expect(headings[0].text, 'Description');
      expect(headings[0].headingLevel, 2);
      expect(headings[1].text, 'Subspecies');
      expect(headings[1].headingLevel, 3);
    });

    test('paragraphs become text blocks, links keep their text', () {
      final List<JournalBlock> texts = blocks
          .where((block) => block.type == JournalBlockType.text)
          .toList();
      expect(texts.first.text, 'The wolf is a wild canine with a coat of fur.');
      // The footnote marker [1] is dropped, not rendered.
      expect(texts.first.text.contains('[1]'), isFalse);
    });

    test('the infobox table is skipped, the content table kept', () {
      final List<JournalBlock> tables = blocks
          .where((block) => block.type == JournalBlockType.table)
          .toList();
      expect(tables.length, 1);
      expect(tables.single.tableHasHeader, isTrue);
      expect(tables.single.tableRows, [
        ['Name', 'Range'],
        ['Grey wolf', 'North'],
        ['Red wolf', 'South'],
      ]);
      // The infobox content never becomes a block.
      expect(
        blocks.any(
          (block) =>
              block.type == JournalBlockType.text &&
              block.text.contains('Canis lupus'),
        ),
        isFalse,
      );
    });

    test('lists become indented text blocks with bullets', () {
      final List<String> texts = blocks
          .where((block) => block.type == JournalBlockType.text)
          .map((block) => block.text)
          .toList();
      expect(texts, contains('• Grey wolf'));
      expect(texts, contains('  • Arctic wolf'));
      expect(texts, contains('• Red wolf'));
      expect(texts, contains('1. First'));
      expect(texts, contains('2. Second'));
    });

    test('images: the content image is a block, the logo is not', () {
      final List<JournalBlock> images = blocks
          .where((block) => block.type == JournalBlockType.image)
          .toList();
      expect(images.length, 1);
      expect(
        images.single.imageValue,
        'https://upload.wikimedia.org/wikipedia/commons/thumb/wolf.jpg/320px-wolf.jpg',
      );
    });

    test('a paragraph that is only one link becomes a link block', () {
      final List<JournalBlock> links = blocks
          .where((block) => block.type == JournalBlockType.link)
          .toList();
      expect(links.length, 1);
      expect(links.single.linkUrl, 'https://example.com/read-more');
      expect(links.single.linkTitle, 'Read more');
    });

    test('headerImageUrl is the first content image, never chrome', () {
      final WikiArticle article = WikiArticle(
        title: 'Wolf',
        wikiName: 'WikiFur (English)',
        articleUrl: 'https://en.wikifur.com/wiki/Wolf',
        blocks: blocks,
      );
      expect(
        article.headerImageUrl,
        'https://upload.wikimedia.org/wikipedia/commons/thumb/wolf.jpg/320px-wolf.jpg',
      );
    });

    test('headerImageUrl is null when the article has no usable image', () {
      const WikiArticle article = WikiArticle(
        title: 'Empty',
        wikiName: 'WikiFur (English)',
        articleUrl: 'https://en.wikifur.com/wiki/Empty',
        blocks: [
          JournalBlock(
            type: JournalBlockType.text,
            data: {'text': 'No images here.'},
          ),
        ],
      );
      expect(article.headerImageUrl, isNull);
    });

    test('a logo-only article has no header image', () {
      final WikiArticle article = WikiArticle(
        title: 'Logo',
        wikiName: 'WikiFur (English)',
        articleUrl: 'https://en.wikifur.com/wiki/Logo',
        blocks: [
          JournalBlock.image(
            kind: 'url',
            value:
                'https://news.furryrefuge.com/wp-content/uploads/2023/05/FURRY_REFUGE-01_2048x2048.png',
          ),
        ],
      );
      expect(article.headerImageUrl, isNull);
    });
  });

  group('WikiClient.fetchArticle', () {
    test('fetches the parse HTML and converts it to blocks', () async {
      final WikiClient client = scriptedClient(
        () => loadJson('wikifur-parse.json'),
      );
      final WikiArticle article = await client.fetchArticle(wikifurEn, 'Wolf');
      expect(article.title, 'Wolf');
      expect(article.wikiName, 'WikiFur (English)');
      expect(article.articleUrl, 'https://en.wikifur.com/wiki/Wolf');
      expect(
        article.blocks.any(
          (block) =>
              block.type == JournalBlockType.heading &&
              block.text == 'Description',
        ),
        isTrue,
      );
    });

    test('a missing page throws WikiSearchException', () async {
      final WikiClient client = scriptedClient(
        () => {
          'error': {
            'code': 'missingtitle',
            'info': 'The page you specified doesn\'t exist.',
          },
        },
      );
      await expectLater(
        client.fetchArticle(wikifurEn, 'No Such Page'),
        throwsA(isA<WikiSearchException>()),
      );
    });
  });

  group('isWikiArticleUrl', () {
    test('MediaWiki article URLs and e621 wiki pages match', () {
      expect(isWikiArticleUrl('https://en.wikifur.com/wiki/Wolf'), isTrue);
      expect(isWikiArticleUrl('https://en.wikipedia.org/wiki/Wolf'), isTrue);
      expect(isWikiArticleUrl('https://e621.net/wiki_pages/mammal'), isTrue);
      expect(
        isWikiArticleUrl('https://derpibooru.org/tags/twilight_sparkle'),
        isTrue,
      );
    });

    test('feed item links do not match', () {
      expect(isWikiArticleUrl('https://flayrah.com/1234'), isFalse);
      expect(isWikiArticleUrl('https://e621.net/posts/1234'), isFalse);
      expect(isWikiArticleUrl('https://derpibooru.org/images/1234'), isFalse);
    });
  });
}
