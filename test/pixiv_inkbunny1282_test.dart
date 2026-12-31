import 'dart:io';

import 'package:e1547/post/data/post.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1282 (Okami 2026-12-31): Pixiv and Inkbunny also have
// writings, missing from Fiction/Stories sources.
void main() {
  test('shared search list includes Pixiv and Inkbunny', () {
    expect(fanficSearchSources, contains(pixivSource));
    expect(fanficSearchSources, contains(inkbunnySource));
    expect(fanficSourceLabel(pixivSource), 'Pixiv');
    expect(fanficSourceLabel(inkbunnySource), 'Inkbunny');
    expect(fanficSearchSources, isNot(contains(wattpadSource)));
  });

  test('pixiv novel search item maps with tags and rating', () {
    final result = pixivNovelSearchResult({
      'id': 123,
      'title': 'A Novel',
      'userName': 'Author',
      'url': 'https://example.invalid/cover.jpg',
      'tags': ['furry', 'R-18'],
      'xRestrict': 1,
    });
    expect(result, isNotNull);
    expect(result!.source, pixivSource);
    expect(result.externalId, '123');
    expect(result.nsfw, isTrue);
    expect(result.tags, contains('furry'));
  });

  test('inkbunny writing only: type txt enters, image does not', () {
    Post post(String ext) => Post(
      id: 456,
      file: null,
      sample: null,
      preview: null,
      width: 400,
      height: 400,
      ext: ext,
      size: 0,
      variants: null,
      tags: const {
        'general': ['furry', 'story'],
      },
      uploaderId: 1,
      uploaderName: 'Writer',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: 'My Story\n\nOnce upon a time.',
      sources: const [],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: false,
        children: [],
      ),
    );
    expect(inkbunnyWritingSearchResult(post('jpg')), isNull);
    final result = inkbunnyWritingSearchResult(post('txt'));
    expect(result!.title, 'My Story');
    expect(
      inkbunnyWritingStory(post('txt')).chapters.single.blocks,
      isNotEmpty,
    );
    expect(parseInkbunnyWritingId('https://inkbunny.net/s/456'), '456');
    expect(isFanficImportInput('https://inkbunny.net/s/456'), isTrue);
    expect(isWritingGalleryImportHost('inkbunny.net'), isTrue);
  });

  test('picker hosts and search dispatch wired', () {
    final String widget = File(
      'lib/studio/widget/fanfics.dart',
    ).readAsStringSync();
    expect(widget, contains("pixivSource => 'www.pixiv.net'"));
    expect(widget, contains("inkbunnySource => 'inkbunny.net'"));
    final String data = File('lib/studio/data/fanfic.dart').readAsStringSync();
    expect(data, contains('_searchPixivNovels'));
    expect(data, contains('_searchInkbunnyWriting'));
    expect(data, contains('types: const [12]'));
  });
}
