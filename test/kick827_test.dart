import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final (int, Object?) Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (int status, Object? body) = handler(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// §827 Kick 403 even guest (Okami 2026-12-20 16:05
/// CST): HAR fetch-metadata shape + WebView fallback.
void main() {
  const source = StreamingSource(
    name: 'Kick',
    kind: StreamingSourceKind.kick,
    baseUrl: 'https://kick.com/browse',
    secret: 'session=x',
  );

  test('§827 headers match the HAR shape', () {
    final web = kickApiHeaders(
      source,
      'https://kick.com/',
      url: 'https://web.kick.com/api/v1/livestreams',
    );
    expect(web['Origin'], 'https://kick.com');
    expect(web['sec-fetch-site'], 'same-site');
    expect(web['Accept-Language'], contains('es-MX'));
    final same = kickApiHeaders(
      source,
      'https://kick.com/following',
      url: 'https://kick.com/api/v2/channels/followed',
    );
    expect(same['sec-fetch-site'], 'same-origin');
    expect(
      kickFetchSite('https://kick.com/', 'https://search.kick.com/api'),
      'same-site',
    );
  });

  test('§827 403 even guest falls back to WebView XHR', () async {
    final adapter = _FakeAdapter((_) => (403, {'error': 'bot check'}));
    final dio = Dio()..httpClientAdapter = adapter;
    String? seenPage;
    String? seenUrl;
    websiteJsonFetcher =
        ({required pageUrl, required url, headers = const {}}) async {
          seenPage = pageUrl;
          seenUrl = url;
          return jsonEncode({
            'data': [
              {'slug': 'canal', 'username': 'canal', 'title': 'Vivo'},
            ],
          });
        };
    addTearDown(() => websiteJsonFetcher = null);
    final response = await kickPublicGet(
      source,
      'https://web.kick.com/api/v1/livestreams',
      referer: 'https://kick.com/',
      queryParameters: {'limit': 24, 'display_language': 'es'},
      dio: dio,
    );
    expect(response.statusCode, 200);
    expect(seenPage, 'https://kick.com/');
    expect(seenUrl, contains('display_language=es'));
    expect(parseKickLivestreams(response.data, source).single.author, 'canal');
    // Session first, guest retry, then WebView.
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests.first.headers['sec-fetch-site'], 'same-site');
    expect(adapter.requests.first.headers['Origin'], 'https://kick.com');
  });
}
