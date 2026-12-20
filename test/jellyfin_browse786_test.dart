import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §786 (Okami 2026-12-20 01:13 CST): Jellyfin Signed
/// in but Home «Nothing here yet». One mixed
/// Audio+Video Items query capped at 200 let music
/// crowd out every video, and Streaming filtered the
/// audio away.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final ({int status, String body}) Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    await requestStream?.drain<void>();
    final result = handler(options);
    return ResponseBody.fromString(
      result.body,
      result.status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

StreamingSource _source() => const StreamingSource(
  name: 'Jellyfin',
  kind: StreamingSourceKind.jellyfin,
  baseUrl: 'https://jelly.example.com',
  // Saved §755 shape: user id + token.
  username: '0123456789abcdef0123456789abcdef',
  secret: 'session-token',
  authKind: 'password',
);

void main() {
  test('§786 video and audio query separately, video first', () async {
    final adapter = _Adapter((options) {
      final String types =
          options.uri.queryParameters['IncludeItemTypes'] ?? '';
      if (types.contains('Movie')) {
        return (
          status: 200,
          body: jsonEncode({
            'Items': [
              {
                'Id': 'm1',
                'Name': 'A Movie',
                'Type': 'Movie',
                'ImageTags': {'Primary': 'tag'},
              },
              {'Id': 's1', 'Name': 'A Series', 'Type': 'Series'},
            ],
          }),
        );
      }
      return (
        status: 200,
        body: jsonEncode({
          'Items': [
            {'Id': 'a1', 'Name': 'A Song', 'Type': 'Audio'},
          ],
        }),
      );
    });
    final entries = await browseStreamingSource(
      _source(),
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(entries.map((e) => e.title), ['A Movie', 'A Song']);
    expect(entries.first.url, contains('/Videos/m1/stream'));
    expect(entries.first.thumbnailUrl, contains('/Images/Primary'));
    expect(entries.last.url, contains('/Audio/a1/stream'));
    expect(entries.last.thumbnailUrl, isEmpty);
    // Current endpoint with userId, two typed queries.
    expect(adapter.requests, hasLength(2));
    for (final request in adapter.requests) {
      expect(request.uri.path, '/Items');
      expect(
        request.uri.queryParameters['userId'],
        '0123456789abcdef0123456789abcdef',
      );
    }
  });

  test('§786 empty typed queries fall back to legacy unfiltered', () async {
    final adapter = _Adapter((options) {
      if (options.uri.path.startsWith('/Users/')) {
        return (
          status: 200,
          body: jsonEncode({
            'Items': [
              {'Id': 'v1', 'Name': 'Home Video', 'Type': 'Video'},
            ],
          }),
        );
      }
      return (status: 200, body: jsonEncode({'Items': []}));
    });
    final entries = await browseStreamingSource(
      _source(),
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(entries.map((e) => e.title), ['Home Video']);
  });

  test('§786 JSON string body parses too', () {
    final entries = parseJellyfinItems(
      jsonEncode({
        'Items': [
          {
            'Id': 'e1',
            'Name': 'Ep 1',
            'Type': 'Episode',
            'SeriesName': 'Beastars',
          },
        ],
      }),
      base: 'https://jelly.example.com',
      token: 't',
      nsfw: false,
    );
    expect(entries.single.title, 'Ep 1');
    expect(entries.single.author, 'Beastars');
    expect(entries.single.secretUrl, isTrue);
  });
}
