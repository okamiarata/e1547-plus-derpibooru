import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

/// §941 (Okami 2026-12-23): Gallery advanced search
/// options as they stand are booru metatags; they only
/// show on compatible sources. Other sources hide them
/// or keep their own verified search options.
void main() {
  List<String?> names(String host, {Map<String, String>? headers}) =>
      PostParams.tagsFilterFor(
        host,
        headers: headers,
      )!.filters.whereType<FilterTag>().map((f) => f.name).toList();

  test('§941 booru family keeps the full advanced set', () {
    for (final String host in [
      'https://e621.net',
      'https://danbooru.donmai.us',
      'https://gelbooru.com',
      'https://my-own-booru.example',
    ]) {
      expect(names(host), [
        'Score',
        'Favorite count',
        'Sort by',
        'Rating',
        'Pool',
        'Child',
        'Parent',
        'Upload date',
        'Status',
      ], reason: host);
    }
  });

  test('§941 Pawchive keeps only its own sort', () {
    expect(names('https://pawchive.pw'), ['Sort by']);
    final ChoiceFilterTag sort =
        PostParams.tagsFilterFor('https://pawchive.pw')!.filters.single
            as ChoiceFilterTag;
    expect(sort.options.map((o) => o.value), [null, 'rank', 'random']);
  });

  test('§941 order/rating sources keep Sort and Rating only', () {
    for (final String host in [
      'https://itaku.ee',
      'https://mangadex.org',
      'https://booth.pm',
      'https://vcl.yerf.org',
    ]) {
      expect(names(host), ['Sort by', 'Rating'], reason: host);
    }
  });

  test('§941 other known sources show no booru options', () {
    for (final String host in [
      'https://www.pixiv.net',
      'https://www.pixiv.net/r18',
      'https://www.newgrounds.com',
      'https://inkbunny.net',
      'https://www.deviantart.com',
      'https://toonkotsu.com',
      'https://sheezy.art',
      'https://tumblr.com',
    ]) {
      expect(PostParams.tagsFilterFor(host), isNull, reason: host);
    }
  });

  test('§941 bubble asks the active source, bubble intact', () {
    final String fab = File(
      'lib/post/widget/search/widget/fab.dart',
    ).readAsStringSync();
    expect(fab, contains('PostParams.tagsFilterFor('));
    expect(fab, contains('SearchPromptFab'));
    expect(fab, isNot(contains('filters: [PostParams.tagsFilter]')));
  });
}
