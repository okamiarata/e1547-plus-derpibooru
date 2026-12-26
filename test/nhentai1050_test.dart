import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1050 list card is partial, detail carries tags by type', () {
    final List<Post> list = parseNhentaiList({
      'result': [
        {
          'id': 520419,
          'english_title': 'Pokérus no Naoshikata',
          'thumbnail': 'galleries/2995100/thumb.jpg',
          'thumbnail_width': 250,
          'thumbnail_height': 349,
          'num_favorites': 8381,
          'tag_ids': [2937, 146468],
        },
      ],
    });
    expect(list, hasLength(1));
    expect(isNhentaiPartialPost(list.single), isTrue);

    final detail = parseNhentaiDetail({
      'id': 520419,
      'title': {'english': 'Pokérus no Naoshikata'},
      'cover': {'path': 'galleries/2995100/cover.jpg'},
      'thumbnail': {'path': 'galleries/2995100/thumb.jpg'},
      'num_favorites': 8381,
      'tags': [
        {'type': 'parody', 'name': 'pokemon'},
        {'type': 'character', 'name': 'gardevoir'},
        {'type': 'tag', 'name': 'big breasts'},
        {'type': 'tag', 'name': 'furry'},
        {'type': 'artist', 'name': 'nomiki'},
        {'type': 'group', 'name': 'nonki na roten'},
        {'type': 'language', 'name': 'english'},
        {'type': 'category', 'name': 'doujinshi'},
      ],
      'pages': [
        {'number': 1, 'path': 'galleries/2995100/1.jpg'},
      ],
    });
    expect(isNhentaiPartialPost(detail.post), isFalse);
    expect(detail.post.tags['copyright'], ['pokemon']);
    expect(detail.post.tags['character'], ['gardevoir']);
    expect(detail.post.tags['artist'], ['nomiki']);
    expect(detail.post.tags['contributor'], ['nonki_na_roten']);
    expect(
      detail.post.allTags,
      containsAll(['big_breasts', 'furry', 'english', 'doujinshi']),
    );
    expect(detail.post.uploaderName, 'nomiki');
    expect(isNhentaiPartialPost(detail.pages.single), isFalse);
  });

  test('§1050 tag tap searches the site field, never plain word', () {
    expect(nhentaiTagSearchTag('general', 'furry'), 'tag:furry');
    expect(nhentaiTagSearchTag('general', 'big_breasts'), 'tag:big_breasts');
    expect(nhentaiTagSearchTag('artist', 'nomiki'), 'artist:nomiki');
    expect(
      nhentaiTagSearchTag('contributor', 'nonki_na_roten'),
      'group:nonki_na_roten',
    );
    expect(nhentaiTagSearchTag('copyright', 'pokemon'), 'parody:pokemon');
    expect(
      nhentaiTagSearchTag('character', 'gardevoir'),
      'character:gardevoir',
    );
    expect(nhentaiTagSearchTag('general', 'english'), 'language:english');
    expect(nhentaiTagSearchTag('general', 'doujinshi'), 'category:doujinshi');
    // The tapped query routes through §1013 syntax.
    expect(
      nhentaiListRoute('tag:big_breasts', 1)!.query['query'],
      contains('tag:"big breasts"'),
    );
    expect(
      nhentaiListRoute('parody:pokemon', 1)!.query['query'],
      contains('parody:"pokemon"'),
    );
    // Prohibited tap/search still answers empty.
    expect(nhentaiListRoute('tag:lolicon', 1), isNull);
  });

  test('§1050 detail fetch wired: partial host, merge, skeleton, tap', () {
    final String query = File('lib/post/data/query.dart').readAsStringSync();
    expect(query, contains('isNhentaiHost(identity.host)'));
    expect(query, contains('isNhentaiPartialPost(incoming)'));
    final String loading = File(
      'lib/post/widget/detail/loading.dart',
    ).readAsStringSync();
    expect('isNhentaiPartialPost(data)'.allMatches(loading), hasLength(2));
    final String tags = File(
      'lib/post/widget/detail/widget/tags.dart',
    ).readAsStringSync();
    expect(tags, contains('nhentaiTagSearchTag(entry.key, tag)'));
    // §1050 artist: row marks the artist tag, tap and
    // subscribe search artist:<tag>, never user 0.
    final String artist = File(
      'lib/post/widget/detail/widget/artist.dart',
    ).readAsStringSync();
    expect(artist, contains("isNhentaiHost(host) ? 'artist:\$artist'"));
    expect('isNhentaiHost(host)'.allMatches(artist), hasLength(4));
  });
}
