import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  final List<String> urls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String url = options.uri.toString();
    urls.add(url);
    final Object body = url.contains('search/categories')
        ? {
            'data': [
              {
                'id': '509658',
                'name': 'Cult of the Lamb',
                'box_art_url': 'https://img/{width}x{height}.jpg',
              },
            ],
          }
        : {
            'data': {
              'livestreams': [
                {
                  'slug': 'culturekicks',
                  'session_title': 'live',
                  'is_live': true,
                },
              ],
              'channels': [
                {'slug': 'cultimative', 'username': 'Cultimative'},
              ],
              'categories': [
                {
                  'id': 1,
                  'name': 'Cult Games',
                  'slug': 'cult-games',
                  'banner': {'url': 'https://img/cult.jpg'},
                },
              ],
            },
          };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// §842 (Okami 2026-12-21 09:01–09:02 CST): searching
/// inside Categories showed streams; it must show
/// categories filtered by the term/tag.
void main() {
  test('§842 submit inside Categories stays in Categories', () {
    for (final StreamingSourceKind kind in [
      StreamingSourceKind.twitch,
      StreamingSourceKind.kick,
      StreamingSourceKind.picarto,
      StreamingSourceKind.hanime,
    ]) {
      expect(
        streamingSearchModeAfterSubmit(
          kind,
          StreamingBrowseMode.categories,
        ),
        StreamingBrowseMode.categories,
      );
      expect(
        streamingSearchModeAfterSubmit(
          kind,
          StreamingBrowseMode.myCategories,
        ),
        StreamingBrowseMode.myCategories,
      );
    }
    // §828 behaviour is untouched.
    expect(
      streamingSearchModeAfterSubmit(
        StreamingSourceKind.twitch,
        StreamingBrowseMode.clips,
      ),
      StreamingBrowseMode.clips,
    );
    expect(
      streamingSearchModeAfterSubmit(
        StreamingSourceKind.twitch,
        StreamingBrowseMode.newStreams,
      ),
      StreamingBrowseMode.newStreams,
    );
  });

  test('§842 Twitch Categories search asks Helix '
      'search/categories and returns folders only', () async {
    final adapter = _FakeAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    const source = StreamingSource(
      name: 'Twitch',
      kind: StreamingSourceKind.twitch,
      baseUrl: 'https://www.twitch.tv',
      secret: 'oauth-token',
    );
    final entries = await searchStreamingCategories(source, 'cult', dio: dio);
    expect(adapter.urls.single, contains('helix/search/categories'));
    expect(adapter.urls.single, contains('query=cult'));
    expect(adapter.urls.any((u) => u.contains('search/channels')), isFalse);
    expect(entries.single.title, 'Cult of the Lamb');
    expect(entries.single.isFolder, isTrue);
    expect(entries.single.isLive, isFalse);
    expect(entries.single.url, contains('directory/category/'));
    expect(entries.single.thumbnailUrl, contains('285x380'));
  });

  test('§842 Kick Categories search keeps only category '
      'folders, never streams or channels', () async {
    final adapter = _FakeAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    const source = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com',
    );
    final entries = await searchStreamingCategories(source, 'cult', dio: dio);
    expect(entries, isNotEmpty);
    expect(entries.every((e) => e.isFolder), isTrue);
    expect(
      entries.any((e) => e.title.toLowerCase().contains('culturekicks')),
      isFalse,
    );
    expect(
      entries.any((e) => e.title.toLowerCase().contains('cultimative')),
      isFalse,
    );
  });

  test('§842 widget routes Categories search to '
      'searchStreamingCategories', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('searchStreamingCategories('));
    expect(widget, contains('streamingCategoryMatchesQuery'));
  });
}
