import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §782 (Okami 2026-12-20 01:04 CST): «Categorias en
/// hanime salen incompletas». One category has 178
/// paginated results on the site; opening it in the
/// app gave a single «Season 1, 60 episodes» folder.
/// The /browse/tags/<tag> folder was not recognised as
/// a category folder, so it fell into the seasons
/// level, and the listing was capped at 60 cards.
class _Fake implements HttpClientAdapter {
  _Fake(this.body);
  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    body,
    200,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  const hanime = StreamingSource(
    name: 'Hanime',
    kind: StreamingSourceKind.hanime,
    baseUrl: 'https://hanime.tv',
    nsfw: true,
  );

  test('§782 category folder URLs are recognised', () {
    expect(
      streamingIsCategoryFolderUrl('https://hanime.tv/browse/tags/wolf'),
      isTrue,
    );
    expect(
      streamingIsCategoryFolderUrl(
        'https://hentaihaven.xxx/rule34/category/wolf/',
      ),
      isTrue,
    );
    expect(
      streamingIsCategoryFolderUrl('https://hanime.tv/videos/hentai/wolf-1'),
      isFalse,
    );
    expect(
      streamingIsCategoryFolderUrl('https://anipm.pk/anime/wolf-1-abcd'),
      isFalse,
    );
  });

  test('§782 opening a category lists all its videos', () async {
    final catalogue = jsonEncode({
      'data': [
        for (int i = 0; i < 178; i++)
          {
            'slug': 'wolf-video-$i',
            'name': 'Wolf Video $i',
            'cover_url': 'https://hanime-cdn.com/$i.jpg',
            'tags': ['wolf'],
            'created_at_unix': 100000 - i,
            'views': i,
          },
        {
          'slug': 'other-1',
          'name': 'Other Video',
          'cover_url': 'https://hanime-cdn.com/other.jpg',
          'tags': ['other'],
          'created_at_unix': 999999,
          'views': 1,
        },
      ],
    });
    final dio = Dio()..httpClientAdapter = _Fake(catalogue);
    final entries = await browseStreamingSource(
      hanime,
      path: 'https://hanime.tv/browse/tags/wolf',
      dio: dio,
    );
    expect(entries, hasLength(178));
    expect(entries.every((e) => !e.isFolder), isTrue);
    expect(entries.first.title, 'Wolf Video 0');
    expect(entries.last.title, 'Wolf Video 177');
    // Category folder count agrees with the listing.
    final folders = hanimeCategoryFolders(
      (jsonDecode(catalogue)['data'] as List)
          .cast<Map<String, dynamic>>()
          .map((row) => row.cast<String, Object?>())
          .toList(),
    );
    expect(folders.firstWhere((f) => f.title == 'Wolf').category, '178 videos');
  });
}
