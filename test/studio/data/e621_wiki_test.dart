import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/wiki/wiki.dart' as e621;
import 'package:flutter_test/flutter_test.dart';

/// Part C data tests: the e621 wiki fetch (by tag name through
/// `wiki_pages.json?search[title]`) and the DText → blocks
/// converter.
///
/// Fixture `test/studio/data/fixtures/feeds/e621-wiki-mammal.json`
/// is the LIVE response fetched from the VM 2026-12-06
/// (`GET https://e621.net/wiki_pages.json?search[title]=mammal`,
/// one page: id 1148, title `mammal`, DText body). It proves the
/// endpoint shape and the 1148 case: the id belongs to the
/// "mammal" page — resolving by numeric id would be meaningless,
/// the title is what identifies the tag's page. The body carries
/// no `[table]`, so the table paths are tested on a synthetic
/// DText block (against the grammar in `lib/markup/`).
void main() {
  List<Map<String, dynamic>> loadMammalFixture() {
    final Object? decoded = jsonDecode(
      File(
        'test/studio/data/fixtures/feeds/e621-wiki-mammal.json',
      ).readAsStringSync(),
    );
    return (decoded! as List).cast<Map<String, dynamic>>();
  }

  /// A scripted e621 wiki client answering `page()` from
  /// [pages] (the search results), recording the requested
  /// query.
  (e621.WikiClient, List<Map<String, String>>) scriptedE621Client(
    List<Map<String, dynamic>> pages,
  ) {
    final List<Map<String, String>> requested = [];
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://e621.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requested.add(
            options.queryParameters.map(
              (key, value) => MapEntry(key, value?.toString() ?? ''),
            ),
          );
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: pages),
          );
        },
      ),
    );
    return (e621.WikiClient(dio: dio), requested);
  }

  group('fetchE621WikiArticle', () {
    test('live mammal fixture: search[title] resolves by tag name', () async {
      final List<Map<String, dynamic>> pages = loadMammalFixture();
      final (e621.WikiClient client, List<Map<String, String>> requested) =
          scriptedE621Client(pages);
      final WikiArticle? article = await fetchE621WikiArticle(
        client: client,
        tag: 'mammal',
      );
      expect(article, isNotNull);
      expect(article!.title, 'mammal');
      expect(article.wikiName, 'e621 Wiki');
      expect(article.articleUrl, 'https://e621.net/wiki_pages/mammal');
      // The request is the title search, never a numeric id.
      expect(requested.single['search[title]'], 'mammal');
      expect(requested.single.keys, isNot(contains('id')));
      // The body converted: the h4. header and the list items.
      expect(
        article.blocks.any(
          (block) =>
              block.type == JournalBlockType.heading &&
              block.headingLevel == 4 &&
              block.text.startsWith('Contemporary mammal species groups'),
        ),
        isTrue,
      );
      expect(
        article.blocks.any(
          (block) =>
              block.type == JournalBlockType.text &&
              block.text.contains('Mammalia'),
        ),
        isTrue,
      );
      // The thumb lines and [section] markers never become blocks.
      expect(
        article.blocks.any(
          (block) =>
              block.type == JournalBlockType.text &&
              block.text.contains('thumb'),
        ),
        isFalse,
      );
    });

    test(
      '1148 is the mammal page, not the artist: an id never resolves',
      () async {
        // A search for the tag 'mammal' returns the page titled
        // 'mammal' (id 1148 in the live fixture) — the resolver
        // matches on the title, so a caller passing an id or a
        // different tag never gets this page by accident.
        final (e621.WikiClient client, _) = scriptedE621Client(
          loadMammalFixture(),
        );
        final WikiArticle? forMammal = await fetchE621WikiArticle(
          client: client,
          tag: 'mammal',
        );
        expect(forMammal?.title, 'mammal');
        final WikiArticle? forArtist = await fetchE621WikiArticle(
          client: client,
          tag: 'some_artist',
        );
        expect(forArtist, isNull);
      },
    );

    test('exact title wins over substring matches', () async {
      final (e621.WikiClient client, _) = scriptedE621Client([
        {
          'id': 1001,
          'title': 'wolf',
          'body': 'The wolf page.',
          'created_at': '2010-03-29T10:52:15.489-04:00',
        },
        {
          'id': 1002,
          'title': 'wolf_(species)',
          'body': 'The species page.',
          'created_at': '2010-03-29T10:52:15.489-04:00',
        },
      ]);
      final WikiArticle? article = await fetchE621WikiArticle(
        client: client,
        tag: 'wolf',
      );
      expect(article?.title, 'wolf');
      expect(article?.blocks.single.text, 'The wolf page.');
    });

    test('no matching page returns null, never throws', () async {
      final (e621.WikiClient client, _) = scriptedE621Client([]);
      expect(
        await fetchE621WikiArticle(client: client, tag: 'no_such_tag'),
        isNull,
      );
      expect(await fetchE621WikiArticle(client: client, tag: ''), isNull);
    });
  });

  group('dtextToBlocks', () {
    test('headers, paragraphs and inline markup', () {
      final List<JournalBlock> blocks = dtextToBlocks(
        'h1. Big title\n\n'
        'The [b]wolf[/b] is a [[domestic_dog|domestic dog]] and a '
        '"grey wolf":https://en.wikipedia.org/wiki/Wolf.\n\n'
        'h6. Tiny header\n\n'
        'Second paragraph with [i]italics[/i].',
      );
      expect(blocks[0].type, JournalBlockType.heading);
      expect(blocks[0].headingLevel, 1);
      expect(blocks[0].text, 'Big title');
      expect(blocks[1].text, 'The wolf is a domestic dog and a grey wolf.');
      expect(
        blocks[1].textSpans
            .where((span) => span.url != null)
            .map((span) => (span.text, span.url)),
        containsAll([
          ('domestic dog', 'https://e621.net/wiki_pages/domestic_dog'),
          ('grey wolf', 'https://en.wikipedia.org/wiki/Wolf'),
        ]),
      );
      expect(blocks[2].headingLevel, 6);
      expect(blocks[2].text, 'Tiny header');
      expect(blocks[3].text, 'Second paragraph with italics.');
    });

    test('lists nest with indentation and bullets', () {
      final List<JournalBlock> blocks = dtextToBlocks(
        '* Mammalia\n** Monotreme\n** Theria\n* Aves\n\n'
        '- "Mammal taxonomy":https://example.com/map\n',
      );
      final List<String> texts = blocks.map((block) => block.text).toList();
      expect(texts, contains('• Mammalia'));
      expect(texts, contains('  • Monotreme'));
      expect(texts, contains('  • Theria'));
      expect(texts, contains('• Aves'));
      // A "- \"text\":url" line is a link block, not a bullet.
      expect(
        blocks.any(
          (block) =>
              block.type == JournalBlockType.link &&
              block.linkUrl == 'https://example.com/map',
        ),
        isTrue,
      );
    });

    test('a standalone link paragraph becomes a link block', () {
      final List<JournalBlock> blocks = dtextToBlocks(
        '"Read more":https://example.com/more\n',
      );
      expect(blocks.length, 1);
      expect(blocks.single.type, JournalBlockType.link);
      expect(blocks.single.linkUrl, 'https://example.com/more');
      expect(blocks.single.linkTitle, 'Read more');
    });

    test('thumb ids are collected in order without duplicates', () {
      expect(
        dtextExamplePostIds('thumb #2413130 thumb #3460691\nthumb #2413130'),
        [2413130, 3460691],
      );
      final List<JournalBlock> blocks = dtextToBlocks(
        'See >>123 and [[wolf]].',
      );
      expect(
        blocks.single.textSpans
            .where((span) => span.url != null)
            .map((span) => span.url),
        containsAll([
          'https://e621.net/posts/123',
          'https://e621.net/wiki_pages/wolf',
        ]),
      );
    });

    test('thumb lines, sections and rules are skipped', () {
      final List<JournalBlock> blocks = dtextToBlocks(
        'thumb #2413130 thumb #3460691\n\n'
        '[section]Mammals[/section]\n\n'
        'Real text.\n\n'
        '+++\n\n'
        'More text.',
      );
      expect(blocks.length, 2);
      expect(blocks[0].text, 'Real text.');
      expect(blocks[1].text, 'More text.');
    });

    test('[table] with [th] header row becomes a table block', () {
      final List<JournalBlock> blocks = dtextToBlocks(
        '[table]\n'
        '[tr][th]Name[/th][th]Range[/th][/tr]\n'
        '[tr][td]Grey wolf[/td][td]North[/td][/tr]\n'
        '[/table]\n',
      );
      expect(blocks.length, 1);
      expect(blocks.single.type, JournalBlockType.table);
      expect(blocks.single.tableHasHeader, isTrue);
      expect(blocks.single.tableRows, [
        ['Name', 'Range'],
        ['Grey wolf', 'North'],
      ]);
    });

    test('[ltable] pipe rows become a table block with header', () {
      final List<JournalBlock> blocks = dtextToBlocks(
        '[ltable]\n'
        'Name | Range\n'
        'Grey wolf | North\n'
        '[/ltable]\n',
      );
      expect(blocks.length, 1);
      expect(blocks.single.type, JournalBlockType.table);
      expect(blocks.single.tableHasHeader, isTrue);
      expect(blocks.single.tableRows, [
        ['Name', 'Range'],
        ['Grey wolf', 'North'],
      ]);
    });

    test('a [table] without [th] has no header row', () {
      final List<JournalBlock> blocks = dtextToBlocks(
        '[table]\n'
        '[tr][td]a[/td][td]b[/td][/tr]\n'
        '[/table]\n',
      );
      expect(blocks.single.tableHasHeader, isFalse);
      expect(blocks.single.tableRows, [
        ['a', 'b'],
      ]);
    });
  });
}
