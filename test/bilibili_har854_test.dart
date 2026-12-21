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

Dio _dio(_Fake fake) => Dio()..httpClientAdapter = fake;

ResponseBody _json(String body) => ResponseBody.fromString(
  body,
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

StreamingSource _src() => const StreamingSource(
  name: 'Bilibili',
  kind: StreamingSourceKind.bilibili,
  baseUrl: 'https://www.bilibili.com',
  secret: 'SESSDATA=x; DedeUserID=42',
);

void main() {
  group('§854 Bilibili HAR Drive 2026-12-21', () {
    test('History rows parse bvid/cid/author_name', () {
      final entries = bilibiliEntriesFromApi({
        'data': {
          'list': [
            {
              'title': 'Video historial',
              'cover': 'http://i1.hdslb.com/a.jpg',
              'author_name': 'autora',
              'history': {
                'oid': 117,
                'bvid': 'BV1zZmZzvEaA',
                'cid': 445,
                'business': 'archive',
              },
            },
          ],
        },
      });
      expect(entries, hasLength(1));
      expect(
        entries.single.url,
        'https://www.bilibili.com/video/BV1zZmZzvEaA?aid=117&cid=445',
      );
      expect(entries.single.author, 'autora');
      expect(entries.single.originId, '117');
    });

    test('Following archive rows keep module_author', () {
      final entries = bilibiliEntriesFromApi({
        'data': {
          'items': [
            {
              'type': 'DYNAMIC_TYPE_AV',
              'modules': {
                'module_author': {'name': 'Creadora'},
                'module_dynamic': {
                  'major': {
                    'archive': {
                      'bvid': 'BV16UUxzLEgh',
                      'aid': 9,
                      'title': 'Dinamica',
                      'cover': 'http://i2.hdslb.com/b.jpg',
                    },
                  },
                },
              },
            },
            {
              'type': 'DYNAMIC_TYPE_DRAW',
              'modules': {
                'module_author': {'name': 'Otra'},
                'module_dynamic': {
                  'major': {
                    'draw': {'items': []},
                  },
                },
              },
            },
          ],
        },
      });
      expect(entries, hasLength(1));
      expect(entries.single.author, 'Creadora');
    });

    test('menu carries History and defined URL exists', () {
      final labels = streamingMenuFor(_src()).map((e) => e.label).toList();
      expect(labels, contains('History'));
      expect(
        streamingDefinedSectionUrl(_src(), StreamingBrowseMode.history),
        'https://www.bilibili.com/history',
      );
    });

    test('Home asks signed WBI rcmd first', () async {
      final fake = _Fake((options) {
        final url = options.uri.toString();
        if (url.contains('/x/web-interface/nav')) {
          return _json(
            '{"code":0,"data":{"wbi_img":{"img_url":"https://i0.hdslb.com/bfs/wbi/abcdefghijklmnopqrstuvwxyz012345.png","sub_url":"https://i0.hdslb.com/bfs/wbi/012345abcdefghijklmnopqrstuvwxyz.png"}}}',
          );
        }
        return _json(
          '{"code":0,"data":{"item":[{"bvid":"BV1xx411c7mD","title":"Home","pic":"//i0.hdslb.com/a.jpg","owner":{"name":"a"}}]}}',
        );
      });
      final entries = await browseStreamingDefinedSection(
        _src(),
        StreamingBrowseMode.newStreams,
        dio: _dio(fake),
      );
      expect(entries, hasLength(1));
      final rcmd = fake.requests
          .map((r) => r.uri.toString())
          .firstWhere((u) => u.contains('feed/rcmd'));
      expect(rcmd, contains('/wbi/index/top/feed/rcmd'));
      expect(rcmd, contains('w_rid='));
      expect(rcmd, contains('fresh_type=4'));
    });

    test('History section asks history/cursor', () async {
      final fake = _Fake(
        (options) => _json(
          '{"code":0,"data":{"cursor":{"max":5,"view_at":6},"list":[{"title":"H","cover":"http://i1.hdslb.com/a.jpg","author_name":"a","history":{"oid":1,"bvid":"BV1zZmZzvEaA","cid":2}}]}}',
        ),
      );
      final entries = await browseStreamingDefinedSection(
        _src(),
        StreamingBrowseMode.history,
        dio: _dio(fake),
      );
      expect(entries, hasLength(1));
      expect(
        fake.requests.single.uri.toString(),
        contains('/x/web-interface/history/cursor?max=0&view_at=0'),
      );
    });

    test('Following asks type=all', () async {
      final fake = _Fake(
        (options) => _json('{"code":0,"data":{"items":[],"offset":"x"}}'),
      );
      await expectLater(
        browseStreamingDefinedSection(
          _src(),
          StreamingBrowseMode.follows,
          dio: _dio(fake),
        ),
        throwsStateError,
      );
      expect(fake.requests.single.uri.toString(), contains('type=all'));
    });
  });
}
