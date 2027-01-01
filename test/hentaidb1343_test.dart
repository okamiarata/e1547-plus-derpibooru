import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1343 parodies gather from book details, deduped, blocked out', () {
    final base = parseHentaiDbCategories(
      '<a href="/comics?tag=Furry">Furry</a>',
    );
    expect(base.where((c) => c.group == 'Parodies'), isEmpty);
    final merged = hentaiDbCategoriesWithParodies(base, [
      'Original',
      'original',
      '  ',
      'Loli',
      'Some Series',
    ]);
    expect(merged.where((c) => c.group == 'Parodies').map((c) => c.query), [
      'parody:original',
      'parody:some_series',
    ]);
    expect(merged.where((c) => c.group == 'Tags').single.name, 'Furry');
  });

  test('§1343 /api/r34 splits: galleries Manga, animations Streaming', () {
    const String body =
        '{"rows":['
        '{"k":"g1","t":"Gallery One","c":"/cm/g1/cover.webp",'
        '"h":"/r34/aaa","v":0},'
        '{"k":"v1","t":"Clip One","c":"/cm/v1/cover.webp",'
        '"h":"/r34/bbb","v":1},'
        '{"k":"g2","t":"loli gallery","h":"/r34/ccc","v":0}]}';
    final comics = parseHentaiDbApiCards(body, section: 'R34Comics');
    expect(comics.map((c) => c.path), ['/r34/aaa']);
    expect(comics.single.face, HentaiDbFace.manga);
    expect(comics.single.section, 'R34');
    final videos = parseHentaiDbApiCards(body, section: 'R34');
    expect(videos.map((c) => c.path), ['/r34/bbb']);
    expect(videos.single.face, HentaiDbFace.video);
  });

  test('§1343 section:r34 query and Categories Sections group', () {
    expect(hentaiDbMangaQuery('section:r34')['section'], 'r34');
    expect(hentaiDbMangaQuery('section:comics')['section'], 'comics');
    expect(hentaiDbMangaQuery('tag:furry').containsKey('section'), isFalse);
    expect(hentaiDbMangaSections.map((c) => c.query), [
      'section:comics',
      'section:r34',
    ]);
    final String page = File(
      'lib/pool/widget/manga_categories.dart',
    ).readAsStringSync();
    expect(page, contains("const ['Sections', 'Tags', 'Parodies']"));
  });
}
