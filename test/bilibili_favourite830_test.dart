import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  final List<({String method, String url, String body})> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String body = requestStream == null
        ? ''
        : utf8.decode(
            await requestStream.fold<List<int>>(
              [],
              (all, chunk) => all..addAll(chunk),
            ),
          );
    calls.add((
      method: options.method,
      url: options.uri.toString(),
      body: body,
    ));
    final Object? data = options.uri.toString().contains('fav/folder')
        ? {
            'code': 0,
            'data': {
              'list': [
                {'id': 777, 'title': 'Favoritos', 'media_count': 3},
              ],
            },
          }
        : {'code': 0, 'message': '0'};
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§830 heart syncs only signed in and posts to favlist', () async {
    const StreamingSource source = StreamingSource(
      id: 1,
      kind: StreamingSourceKind.bilibili,
      name: 'Bilibili',
      baseUrl: 'https://www.bilibili.com',
      secret: 'SESSDATA=x; DedeUserID=424242; bili_jct=csrf123',
    );
    expect(streamingLikeSyncsWithAccount(source), isTrue);
    expect(streamingLikeSyncsWithAccount(source.copyWith(secret: '')), isFalse);
    final adapter = _FakeAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    const StreamingEntry entry = StreamingEntry(
      title: 'Video',
      url: 'https://www.bilibili.com/video/BV1ee411c7mD',
      originId: '98765',
    );
    await bilibiliSetFavourite(source, entry, favourite: true, dio: dio);
    final post = adapter.calls.last;
    expect(post.method, 'POST');
    expect(post.url, contains('x/v3/fav/resource/deal'));
    expect(post.body, contains('rid=98765'));
    expect(post.body, contains('type=2'));
    expect(post.body, contains('add_media_ids=777'));
    expect(post.body, contains('csrf=csrf123'));
    await bilibiliSetFavourite(source, entry, favourite: false, dio: dio);
    expect(adapter.calls.last.body, contains('del_media_ids=777'));
  });

  test('§830 card rows carry numeric aid as originId', () {
    final entries = bilibiliEntriesFromApi({
      'data': {
        'item': [
          {'bvid': 'BV1ee411c7mD', 'title': 'Video', 'id': 98765},
        ],
      },
    });
    expect(entries.single.originId, '98765');
  });
}
