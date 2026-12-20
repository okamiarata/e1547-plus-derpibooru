import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Object? Function(String url) handler;
  final List<String> urls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    urls.add(options.uri.toString());
    return ResponseBody.fromString(
      jsonEncode(handler(options.uri.toString())),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

StreamingSource _source() => const StreamingSource(
  id: 1,
  kind: StreamingSourceKind.bilibili,
  name: 'Bilibili',
  baseUrl: 'https://www.bilibili.com',
  secret: 'SESSDATA=redacted; DedeUserID=12345',
);

Map<String, Object?> _row(String bvid, String title) => {
  'code': 0,
  'data': {
    'result': [
      {
        'bvid': bvid,
        'title': title,
        'pic': '//i0.hdslb.com/a.jpg',
        'author': 'autor',
      },
    ],
    'archives': [
      {
        'bvid': bvid,
        'title': title,
        'pic': '//i0.hdslb.com/a.jpg',
        'owner': {'name': 'autor'},
      },
    ],
    'items': [
      {
        'modules': {
          'module_dynamic': {
            'major': {
              'archive': {
                'bvid': bvid,
                'title': title,
                'cover': 'https://i0.hdslb.com/b.jpg',
              },
            },
          },
        },
      },
    ],
  },
};

void main() {
  test('§792 category opens region API, not one generic card', () async {
    final adapter = _FakeAdapter((_) => _row('BV1aa411c7mD', 'Kichiku'));
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await browseStreamingDefinedSection(
      _source(),
      StreamingBrowseMode.categories,
      dio: dio,
      urlOverride: 'https://www.bilibili.com/c/kichiku/',
    );
    expect(entries.single.title, 'Kichiku');
    expect(adapter.urls.single, contains('dynamic/region'));
    expect(adapter.urls.single, contains('rid=119'));
  });

  test('§793 search uses search JSON API', () async {
    final adapter = _FakeAdapter((_) => _row('BV1bb411c7mD', 'Furry'));
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await searchStreamingSource(_source(), 'furry', dio: dio);
    expect(entries.single.title, 'Furry');
    expect(adapter.urls.single, contains('search/type'));
    expect(adapter.urls.single, contains('keyword=furry'));
  });

  test('§795 favourites and §796 playlists/profile use account APIs', () async {
    final adapter = _FakeAdapter((url) {
      if (url.contains('fav/folder')) {
        return {
          'code': 0,
          'data': {
            'list': [
              {'id': 777, 'title': 'Favoritos', 'media_count': 3},
            ],
          },
        };
      }
      return _row('BV1dd411c7mD', 'De la cuenta');
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final playlists = await browseStreamingDefinedSection(
      _source(),
      StreamingBrowseMode.playlists,
      dio: dio,
    );
    expect(playlists.single.title, 'Favoritos');
    expect(playlists.single.isFolder, isTrue);
    final favourites = await browseStreamingDefinedSection(
      _source(),
      StreamingBrowseMode.favourites,
      dio: dio,
    );
    expect(favourites.single.title, 'De la cuenta');
    expect(adapter.urls.any((u) => u.contains('fav/resource/list')), isTrue);
    final profile = await browseStreamingDefinedSection(
      _source(),
      StreamingBrowseMode.profile,
      dio: dio,
    );
    expect(profile.single.title, 'De la cuenta');
    expect(adapter.urls.any((u) => u.contains('space/arc/search')), isTrue);
  });

  test('§794 following uses dynamic feed API', () async {
    final adapter = _FakeAdapter((_) => _row('BV1cc411c7mD', 'Seguido'));
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await browseStreamingDefinedSection(
      _source(),
      StreamingBrowseMode.follows,
      dio: dio,
    );
    expect(entries.single.title, 'Seguido');
    expect(entries.single.thumbnailUrl, isNotEmpty);
    expect(adapter.urls.single, contains('web-dynamic/v1/feed/all'));
  });
}
