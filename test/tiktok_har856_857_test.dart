import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object? body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

StreamingSource _video() => const StreamingSource(
  name: 'TikTok Video',
  kind: StreamingSourceKind.tiktok,
  baseUrl: 'https://www.tiktok.com/foryou',
  username: 'okamiarata',
  secret: 'sessionid=x',
);

StreamingSource _live() => const StreamingSource(
  name: 'TikTok Live',
  kind: StreamingSourceKind.tiktok,
  baseUrl: 'https://www.tiktok.com/live',
  username: 'okamiarata',
  secret: 'sessionid=x',
);

Map<String, Object?> _item(String id) => {
  'id': id,
  'desc': 'Video $id',
  'author': {'id': '99$id', 'uniqueId': 'creadora', 'nickname': 'Creadora'},
  'video': {'cover': 'https://p16-sign.tiktokcdn.com/c-$id.jpg'},
};

void main() {
  group('§856 TikTok Video HAR Drive 2026-12-21', () {
    test('itemList, user_list, collectionList, playList parse', () {
      final entries = parseTikTokApiCards({
        'itemList': [_item('7703310543288847617')],
        'user_list': [
          {
            'user_info': {
              'uid': '123',
              'unique_id': 'loba',
              'nickname': 'Loba',
              'sec_uid': 'SEC',
            },
          },
        ],
        'collectionList': [
          {
            'collectionId': '7344549248392727302',
            'name': 'arte tips',
            'total': '25',
            'userName': 'okamiarata',
          },
        ],
        'playList': [
          {
            'id': '7693230401171163935',
            'mixId': '7693230401171163935',
            'name': 'bricksets',
            'mixName': 'bricksets',
            'videoCount': 2,
          },
        ],
      }, _video());
      expect(entries, hasLength(4));
      expect(entries.first.originId, '7703310543288847617');
      expect(entries[1].url, 'https://www.tiktok.com/@loba');
      expect(entries[2].isFolder, isTrue);
      expect(entries[3].title, 'bricksets');
    });

    test('Following asks following/item_list', () async {
      final fake = _Fake(
        (options) => _json({
          'itemList': [_item('7703310543288847617')],
          'hasMore': true,
          'cursor': '123',
        }),
      );
      final dio = Dio()..httpClientAdapter = fake;
      final entries = await browseStreamingDefinedSection(
        _video(),
        StreamingBrowseMode.follows,
        dio: dio,
      );
      expect(entries, hasLength(1));
      expect(fake.requests.single.uri.path, '/api/following/item_list/');
    });

    test('search user tab asks search/user/full', () async {
      final fake = _Fake(
        (options) => _json({
          'user_list': [
            {
              'user_info': {'uid': '1', 'unique_id': 'furry', 'nickname': 'F'},
            },
          ],
        }),
      );
      final dio = Dio()..httpClientAdapter = fake;
      final entries = await searchTikTok(_video(), 'user:furry', dio: dio);
      expect(entries, hasLength(1));
      expect(fake.requests.single.uri.path, '/api/search/user/full/');
    });

    test('heart syncs Video signed in, not Live', () {
      expect(streamingLikeSyncsWithAccount(_video()), isTrue);
      expect(streamingLikeSyncsWithAccount(_live()), isFalse);
    });
  });

  group('§857 TikTok Live HAR Drive 2026-12-21', () {
    test('webcast feed rows parse as lives', () {
      final entries = parseTikTokLiveFeed({
        'data': [
          {
            'type': 1,
            'rid': '1',
            'data': {
              'id_str': '7721771973839948564',
              'title': 'BIENVENIDOS',
              'user_count': 1721,
              'owner_user_id': 7709965025738327061,
              'owner': {'unique_id': 'streamer', 'nickname': 'Streamer'},
              'cover': {
                'url_list': ['https://p16-sign.tiktokcdn.com/live.jpg'],
              },
            },
          },
        ],
      }, _live());
      expect(entries, hasLength(1));
      expect(entries.single.isLive, isTrue);
      expect(entries.single.url, 'https://www.tiktok.com/@streamer/live');
      expect(entries.single.creatorId, '7709965025738327061');
    });

    test('drawer tabs parse as category folders', () {
      final entries = parseTikTokLiveDrawerTabs({
        'data': [
          {
            'tab_name': 'Gaming',
            'sub_tabs': [
              {
                'tab_name': 'Minecraft',
                'cover_url': 'https://p16-sign.tiktokcdn.com/m.jpg',
                'viewer_count': 43830,
              },
            ],
          },
        ],
      }, _live());
      expect(entries, hasLength(1));
      expect(entries.single.title, 'Minecraft');
      expect(entries.single.isFolder, isTrue);
    });

    test('Live Home asks webcast/feed channel 86', () async {
      final fake = _Fake(
        (options) => _json({
          'data': [
            {
              'type': 1,
              'data': {
                'id_str': '1',
                'title': 'Live uno',
                'user_count': 10,
                'owner': {'unique_id': 'uno', 'nickname': 'Uno'},
                'cover': {'url_list': <String>[]},
              },
            },
          ],
          'extra': {'max_time': 999, 'has_more': true},
        }),
      );
      final dio = Dio()..httpClientAdapter = fake;
      final entries = await browseStreamingDefinedSection(
        _live(),
        StreamingBrowseMode.newStreams,
        dio: dio,
      );
      expect(entries, hasLength(1));
      expect(fake.requests.single.uri.path, '/webcast/feed/');
      expect(fake.requests.single.uri.queryParameters['channel_id'], '86');
    });
  });
}
