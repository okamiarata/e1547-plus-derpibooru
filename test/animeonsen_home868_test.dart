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

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

const _source = StreamingSource(
  name: 'AnimeOnsen',
  kind: StreamingSourceKind.animeonsen,
  baseUrl: 'https://www.animeonsen.xyz',
);

void main() {
  group('§868 AnimeOnsen Home (HAR)', () {
    test('spotlight leads page 1, deduped against index', () async {
      final fake = _Fake((options) {
        if (options.uri.path.endsWith('/recent/spotlight')) {
          return _json({
            'content': [
              {
                'content_id': 'aaa',
                'content_title': ['Original', 'English Title'],
                'content_description': 'desc',
              },
            ],
          });
        }
        expect(options.uri.path, '/v4/content/index');
        expect(options.uri.queryParameters['start'], '0');
        expect(options.uri.queryParameters['limit'], '30');
        return _json({
          'cursor': {
            'start': 0,
            'limit': 30,
            'next': [true, 1125],
          },
          'content': [
            {
              'content_id': 'aaa',
              'content_title': 'Original',
              'content_title_en': 'English Title',
              'total_episodes': 9,
            },
            {
              'content_id': 'bbb',
              'content_title': 'Otro',
              'total_episodes': 12,
            },
          ],
        });
      });
      final entries = await browseStreamingDefinedSection(
        _source,
        StreamingBrowseMode.newStreams,
        dio: Dio()..httpClientAdapter = fake,
      );
      expect(entries.map((e) => e.originId), ['aaa', 'bbb']);
      expect(entries.first.title, 'English Title');
      expect(entries.first.category, 'Spotlight');
      expect(entries.first.thumbnailUrl, contains('/1200x360/aaa'));
      expect(entries.last.category, '12 episodes');
    });

    test('page 2 asks start=30 without spotlight', () async {
      final fake = _Fake((options) {
        expect(options.uri.path, '/v4/content/index');
        expect(options.uri.queryParameters['start'], '30');
        return _json({
          'content': [
            {'content_id': 'ccc', 'content_title': 'Tercero'},
          ],
        });
      });
      final entries = await browseStreamingDefinedSection(
        _source,
        StreamingBrowseMode.newStreams,
        dio: Dio()..httpClientAdapter = fake,
        page: 2,
      );
      expect(entries.single.originId, 'ccc');
      expect(fake.requests, hasLength(1));
    });
  });
}
