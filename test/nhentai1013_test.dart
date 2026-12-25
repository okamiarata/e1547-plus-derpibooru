import 'package:e1547/post/post.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1013 search functions verbatim, suggested by name', () {
    expect(
      [for (final f in nhentaiSearchFunctions) f.template],
      [
        'tag:...',
        'artist:...',
        'parody:...',
        'character:...',
        'group:...',
        'language:...',
        'category:...',
        'pages:N',
        'favorites:N',
        'uploaded:Nd',
        'title:"..."',
        'jtitle:"..."',
      ],
    );
    expect(nhentaiSearchFunctionMatches('ta'), ['tag:']);
    expect(nhentaiSearchFunctionMatches('t'), ['tag:', 'title:"']);
    expect(nhentaiSearchFunctionMatches('pages'), ['pages:']);
    // A term already carrying a value suggests nothing:
    // no value autocomplete route is verified.
    expect(nhentaiSearchFunctionMatches('tag:fur'), isEmpty);
    expect(nhentaiSearchFunctionMatches('furry'), isEmpty);
    expect(nhentaiSearchFunctionMatches(''), isEmpty);
  });

  test('§1013 applied example tag:"furry" and quoted phrases', () {
    // Okami 2026-12-25 14:12 CST: tag:"furry" applied in
    // the search bar; unquoted input normalizes to it.
    expect(
      nhentaiListRoute('tag:"furry"', 1)!.query['query'],
      contains('tag:"furry"'),
    );
    expect(
      nhentaiListRoute('tag:furry', 1)!.query['query'],
      contains('tag:"furry"'),
    );
    final route = nhentaiListRoute(
      'artist:mr_e title:"wolf tales" jtitle:"ookami" '
      'category:"artist cg" language:english',
      2,
    )!;
    expect(route.query['query'], contains('artist:"mr e"'));
    expect(route.query['query'], contains('title:"wolf tales"'));
    expect(route.query['query'], contains('jtitle:"ookami"'));
    expect(route.query['query'], contains('category:"artist cg"'));
    expect(route.query['query'], contains('language:"english"'));
    expect(route.query['page'], 2);
  });

  test('§1013 numeric functions pass verbatim with operators', () {
    final route = nhentaiListRoute(
      'pages:>20 favorites:>=100 uploaded:<7d',
      1,
    )!;
    expect(route.query['query'], contains('pages:>20'));
    expect(route.query['query'], contains('favorites:>=100'));
    expect(route.query['query'], contains('uploaded:<7d'));
    expect(route.query['query'], contains('-lolicon'));
  });

  test('§1013 advanced search: own controls, no booru controls', () {
    final NestedFilterTag filter = PostParams.tagsFilterFor(
      'https://nhentai.net',
    )!;
    final List<String> tags = [
      for (final config in filter.filters)
        if (config is FilterTag) config.tag,
    ];
    expect(tags, [
      'order',
      'tag',
      'artist',
      'parody',
      'character',
      'group',
      'language',
      'category',
      'pages',
      'favorites',
      'uploaded',
      'title',
      'jtitle',
    ]);
    // No booru-only controls the site does not answer.
    expect(tags, isNot(contains('score')));
    expect(tags, isNot(contains('rating')));
    expect(tags, isNot(contains('inpool')));
    expect(tags, isNot(contains('status')));
  });

  test('§1013 hard block: loli/shota never navigable', () {
    expect(nhentaiListRoute('tag:loli', 1), isNull);
    expect(nhentaiListRoute('tag:"shota"', 1), isNull);
    expect(nhentaiListRoute('loli', 1), isNull);
    expect(nhentaiListRoute('title:"lolicon tales"', 1), isNull);
    expect(nhentaiListRoute('tag:kodomo', 1), isNull);
    // Negated exclusions stay allowed.
    expect(nhentaiListRoute('-tag:loli tag:furry', 1), isNotNull);
    // Safe search intact.
    expect(nhentaiListRoute('tag:furry', 1), isNotNull);
  });
}
