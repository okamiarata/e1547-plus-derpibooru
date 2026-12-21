// §849 (Okami 2026-12-21 12:45 CST, HAR
// bilibili_video_like_playlist): like and favlist are
// separate site actions; the folder picker names
// fav_state per folder and deal writes per folder.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  final List<({String method, String url, String body})> calls = [];
  int favState = 0;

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
    final String url = options.uri.toString();
    final Object? data = url.contains('fav/folder')
        ? {
            'code': 0,
            'data': {
              'count': 2,
              'list': [
                {
                  'id': 111,
                  'title': 'Default',
                  'fav_state': favState,
                  'media_count': 1,
                },
                {
                  'id': 222,
                  'title': 'owo',
                  'fav_state': favState,
                  'media_count': 3,
                },
              ],
            },
          }
        : {'code': 0, 'message': 'OK'};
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
  const source = StreamingSource(
    id: 1,
    kind: StreamingSourceKind.bilibili,
    name: 'Bilibili',
    baseUrl: 'https://www.bilibili.com',
    secret: 'DedeUserID=42; bili_jct=csrf123; SESSDATA=x',
  );
  const entry = StreamingEntry(
    title: 'Video',
    url: 'https://www.bilibili.com/video/BV1nCUAznEQq/',
    originId: '98765',
  );

  test('heart likes and favlists, picker asks fav_state', () async {
    final _Fake fake = _Fake();
    await bilibiliSetFavourite(
      source,
      entry,
      favourite: true,
      dio: Dio()..httpClientAdapter = fake,
    );
    final like = fake.calls.firstWhere((c) => c.url.contains('archive/like'));
    expect(like.method, 'POST');
    expect(like.body, contains('aid=98765'));
    expect(like.body, contains('like=1'));
    final picker = fake.calls.firstWhere((c) => c.url.contains('fav/folder'));
    expect(picker.url, contains('type=2'));
    expect(picker.url, contains('rid=98765'));
    expect(picker.url, contains('up_mid=42'));
    final deal = fake.calls.last;
    expect(deal.url, contains('fav/resource/deal'));
    expect(deal.body, contains('add_media_ids=111'));
    expect(deal.body, contains('platform=web'));
  });

  test('un-heart unlikes and removes from every fav_state folder', () async {
    final _Fake fake = _Fake()..favState = 1;
    await bilibiliSetFavourite(
      source,
      entry,
      favourite: false,
      dio: Dio()..httpClientAdapter = fake,
    );
    final like = fake.calls.firstWhere((c) => c.url.contains('archive/like'));
    expect(like.body, contains('like=2'));
    final deals = fake.calls
        .where((c) => c.url.contains('fav/resource/deal'))
        .toList();
    expect(deals, hasLength(2));
    expect(deals[0].body, contains('del_media_ids=111'));
    expect(deals[1].body, contains('del_media_ids=222'));
  });

  test('playlists list asks the video-folder type', () async {
    final _Fake fake = _Fake();
    final List<StreamingEntry> folders = await browseBilibiliPlaylists(
      source,
      dio: Dio()..httpClientAdapter = fake,
    );
    expect(fake.calls.single.url, contains('type=2'));
    expect(fake.calls.single.url, contains('up_mid=42'));
    expect(folders.map((f) => f.title), ['Default', 'owo']);
  });
}
