import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/md5.dart';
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
  secret: 'SESSDATA=x; DedeUserID=424242',
);

Map<String, Object?> _nav() => {
  'code': -101,
  'data': {
    'wbi_img': {
      'img_url':
          'https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png',
      'sub_url':
          'https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png',
    },
  },
};

void main() {
  test('§829 md5 vectors and WBI mixin/signing', () {
    expect(md5Hex(''), 'd41d8cd98f00b204e9800998ecf8427e');
    expect(md5Hex('abc'), '900150983cd24fb0d6963f7d28e17f72');
    final String mixin = bilibiliWbiMixinKey(
      '7cd084941338484aae1ad9425b84077c',
      '4932caff0ff746eab6f01bf08b70ac45',
    );
    expect(mixin.length, 32);
    final Map<String, String> signed = bilibiliWbiSignedParams(
      {'mid': '2', 'pn': '1'},
      mixin,
      wts: 1700000000,
    );
    expect(signed['wts'], '1700000000');
    expect(signed['w_rid'], md5Hex('mid=2&pn=1&wts=1700000000$mixin'));
  });

  test('§829 profile uses signed WBI uploads route', () async {
    final adapter = _FakeAdapter((url) {
      if (url.contains('/nav')) return _nav();
      return {
        'code': 0,
        'data': {
          'list': {
            'vlist': [
              {
                'bvid': 'BV1ee411c7mD',
                'title': 'Mi video',
                'pic': '//i0.hdslb.com/a.jpg',
                'author': 'Okami',
              },
            ],
          },
        },
      };
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await browseStreamingDefinedSection(
      _source(),
      StreamingBrowseMode.profile,
      dio: dio,
    );
    expect(entries.single.title, 'Mi video');
    final String uploads = adapter.urls.last;
    expect(uploads, contains('x/space/wbi/arc/search'));
    expect(uploads, contains('w_rid='));
    expect(uploads, contains('mid=424242'));
  });

  test('§829 walled/empty uploads show real profile card', () async {
    final adapter = _FakeAdapter((url) {
      if (url.contains('/nav')) return _nav();
      if (url.contains('web-interface/card')) {
        return {
          'code': 0,
          'data': {
            'card': {
              'name': 'Okami Arata',
              'face': 'https://i0.hdslb.com/face.jpg',
              'sign': 'hola',
              'fans': 12,
            },
          },
        };
      }
      return {'code': -352, 'message': 'risk control'};
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await browseStreamingDefinedSection(
      _source(),
      StreamingBrowseMode.profile,
      dio: dio,
    );
    expect(entries.single.title, 'Okami Arata');
    expect(entries.single.thumbnailUrl, contains('face.jpg'));
    expect(entries.single.category, contains('no uploads'));
  });
}
