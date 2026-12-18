import 'dart:convert';
import 'dart:io';

import 'package:e1547/post/data/hanime.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §688 HARs (sanitized): HentaiLa catalogue devalue
  // data, /media/<slug>/<ep>; Hanime /search?q=,
  // /browse/tags/, /browse/random|trending|seasons,
  // /playlists/<id>, gallery channels + path paging.
  test('§688 HentaiLa catalogo devalue parser', () {
    final String json = jsonEncode({
      'type': 'data',
      'nodes': [
        {'type': 'skip'},
        {
          'type': 'data',
          'data': [
            {'results': 1, 'total': 2},
            [3],
            1,
            {
              'id': 4,
              'slug': 5,
              'title': 6,
              'synopsis': 7,
              'category': 8,
              'categoryId': 9,
            },
            42,
            'some-title',
            'Some Title',
            'Synopsis',
            'ova',
            1,
          ],
        },
      ],
    });
    final entries = parseHentaiLaCatalogoData(
      json,
      const StreamingSource(
        id: 1,
        kind: StreamingSourceKind.hentaila,
        name: 'HentaiLa',
        baseUrl: 'https://hentaila.com',
      ),
    );
    expect(entries.single.title, 'Some Title');
    expect(entries.single.url, 'https://hentaila.com/media/some-title/1');
    expect(
      entries.single.thumbnailUrl,
      'https://cdn.hentaila.com/covers/42.jpg',
    );
    expect(isEpisodePageUrl(entries.single.url), isTrue);
  });

  test('§688 Hanime gallery channels and paging', () {
    expect(
      hanimeImagesUrl(tags: 'furry futa'),
      'https://hanime.tv/browse/images?channels=furry%2Cfuta',
    );
    expect(hanimeImagesUrl(page: 2), 'https://hanime.tv/browse/images/2');
  });

  test('§688 routes wired in search', () {
    final String src = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    for (final String route in [
      '/catalogo/__data.json',
      'genre:',
      'letter:',
      'https://hanime.tv/browse/random',
      'https://hanime.tv/browse/trending',
      'https://hanime.tv/browse/seasons?year=',
      'https://hanime.tv/browse/tags/',
      'https://hanime.tv/search?q=',
    ]) {
      expect(src, contains(route), reason: route);
    }
  });
}
