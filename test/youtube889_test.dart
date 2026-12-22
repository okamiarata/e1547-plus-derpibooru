import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/sha1.dart';
import 'package:e1547/shared/data/website_document.dart';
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

Map<String, Object?> _card(String title) => {
  'contents': [
    {
      'lockupViewModel': {
        'contentId': 'abcdefghijk',
        'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
        'metadata': {
          'lockupMetadataViewModel': {
            'title': {'content': title},
          },
        },
      },
    },
  ],
};

const StreamingSource _source = StreamingSource(
  name: 'YouTube',
  kind: StreamingSourceKind.youtube,
  baseUrl: 'https://www.youtube.com',
  secret: 'SAPISID=testvalue; __Secure-3PAPISID=v3; SID=x',
);

void main() {
  test('§889 SHA-1 standard vectors', () {
    expect(
      sha1Hex(utf8.encode('')),
      'da39a3ee5e6b4b0d3255bfef95601890afd80709',
    );
    expect(
      sha1Hex(utf8.encode('abc')),
      'a9993e364706816aba3e25717850c26c9cd0d89d',
    );
    expect(
      sha1Hex(
        utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
      ),
      '84983e441c3bd26ebaae4aa1f95129e5e54670f1',
    );
  });

  test('§889 SAPISIDHASH auth headers from saved cookies', () {
    final Map<String, String> headers = youTubeAuthHeaders(
      _source.secret,
      timestampSeconds: 1700000000,
    );
    expect(
      headers['Authorization'],
      'SAPISIDHASH 1700000000_6e04da6c2174dc7c9d070eb97fcb05ff186057ec '
      'SAPISID3PHASH 1700000000_3e9cbaa2c5dd4b4ac3177bdea56065a3436f39e0',
    );
    expect(headers['X-Origin'], 'https://www.youtube.com');
    expect(headers['X-Goog-AuthUser'], '0');
    expect(youTubeAuthHeaders('SID=x'), isEmpty);
    expect(youTubeAuthHeaders(''), isEmpty);
  });

  test('§889 loggedOut detection', () {
    expect(
      youTubeInnertubeLoggedOut({
        'responseContext': {
          'mainAppWebResponseContext': {'loggedOut': true},
        },
      }),
      isTrue,
    );
    expect(youTubeInnertubeLoggedOut({'error': {}}), isTrue);
    expect(youTubeInnertubeLoggedOut(_card('x')), isFalse);
  });

  test('§889 Home reads signed Innertube before the document', () async {
    final fake = _Fake((options) {
      if (options.uri.path.contains('/youtubei/v1/browse')) {
        return _json(_card('Video lobo'));
      }
      return ResponseBody.fromString('<html>shell</html>', 200);
    });
    final dio = Dio()..httpClientAdapter = fake;
    final entries = await browseYouTubeSection(
      _source,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(entries.single.title, 'Video lobo');
    final RequestOptions browse = fake.requests.single;
    expect(browse.uri.path, contains('/youtubei/v1/browse'));
    expect('${browse.headers['Authorization']}', startsWith('SAPISIDHASH '));
    expect(browse.headers['Cookie'], _source.secret);
  });

  test('§889 poster loggedOut falls through to signed Dio', () async {
    websiteJsonPoster =
        ({
          required String pageUrl,
          required String url,
          required String body,
          bool csrfTokenFromPage = false,
          Map<String, String> headers = const {},
        }) async => jsonEncode({
          'responseContext': {
            'mainAppWebResponseContext': {'loggedOut': true},
          },
          'contents': [
            {
              'richSectionRenderer': {
                'content': {
                  'feedNudgeRenderer': {
                    'title': {
                      'runs': [
                        {'text': 'Busca algo para comenzar'},
                      ],
                    },
                  },
                },
              },
            },
          ],
        });
    addTearDown(() => websiteJsonPoster = null);
    final fake = _Fake((_) => _json(_card('Firmado')));
    final Object? data = await youTubeInnertubePost(_source, 'browse', {
      'browseId': 'FEwhat_to_watch',
    }, dio: Dio()..httpClientAdapter = fake);
    expect(parseYouTubeInnertubeCards(data, _source).single.title, 'Firmado');
    expect(
      '${fake.requests.single.headers['Authorization']}',
      startsWith('SAPISIDHASH '),
    );
  });
}
