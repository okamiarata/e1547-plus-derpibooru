import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

StreamingSource _src() => StreamingSource(
  name: 'YouTube',
  kind: StreamingSourceKind.youtube,
  baseUrl: 'https://www.youtube.com',
  secret: 'SAPISID=abc',
);

String _hexEscaped(Object? data) => utf8
    .encode(jsonEncode(data))
    .map((b) => '\\x${b.toRadixString(16).padLeft(2, '0')}')
    .join();

void main() {
  group('§809 YouTube Home embedded state', () {
    test('hex-escaped ytInitialData yields real cards, no ads', () {
      final String html =
          "<script>ytInitialData = '${_hexEscaped({
            'contents': {
              'richGridRenderer': {
                'contents': [
                  {
                    'richItemRenderer': {
                      'content': {
                        'videoRenderer': {
                          'videoId': 'abcdefghijk',
                          'title': {
                            'runs': [
                              {'text': 'Lobo cafecito'},
                            ],
                          },
                          'ownerText': {
                            'runs': [
                              {'text': 'Okami Arata'},
                            ],
                          },
                          'thumbnail': {
                            'thumbnails': [
                              {'url': 'https://i.ytimg.com/vi/abcdefghijk/hq.jpg'},
                            ],
                          },
                        },
                      },
                    },
                  },
                  {
                    'promotedVideoRenderer': {
                      'videoId': 'zzzzzzzzzzz',
                      'title': {'simpleText': 'Ad'},
                    },
                  },
                ],
              },
            },
          })}';</script>";
      final List<StreamingEntry> entries = parseStreamingDefinedCards(
        html,
        _src(),
        'https://m.youtube.com/',
      );
      expect(entries.length, 1);
      expect(entries.single.title, 'Lobo cafecito');
      expect(entries.single.author, 'Okami Arata');
      expect(entries.single.url, 'https://www.youtube.com/watch?v=abcdefghijk');
    });

    test('plain-object ytInitialData (desktop shape) parses', () {
      final String html =
          '<script>var ytInitialData = ${jsonEncode({
            'contents': [
              {
                'playlistVideoRenderer': {
                  'videoId': '12345678901',
                  'title': {'simpleText': 'Liked one'},
                },
              },
            ],
          })};</script>';
      final List<StreamingEntry> entries = parseYouTubeEmbeddedCards(
        html,
        _src(),
      );
      expect(entries.single.title, 'Liked one');
      expect(entries.single.thumbnailUrl, contains('12345678901'));
    });

    test('empty shell Signed in does not blame the session', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _Fake(
          (_) => ResponseBody.fromString(
            '<html>shell</html>',
            200,
            headers: {
              Headers.contentTypeHeader: ['text/html'],
            },
          ),
        );
      await expectLater(
        browseStreamingDefinedSection(
          _src(),
          StreamingBrowseMode.newStreams,
          dio: dio,
        ),
        throwsA(
          predicate(
            (Object e) =>
                '$e'.contains('even with your saved session') &&
                '$e'.contains('HAR'),
          ),
        ),
      );
    });
  });
}

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}
