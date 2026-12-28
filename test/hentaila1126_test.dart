// §1126: HentaiLa search «incest» answered without
// catalogue results + Sign in (Okami 2026-12-28).
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  final List<Uri> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    final Map<String, String> q = options.uri.queryParameters;
    Object body;
    if (q['search'] == 'incest') {
      body = {'nodes': []};
    } else if (q['genre'] == 'incesto') {
      body = {
        'nodes': [
          {
            'data': [
              {
                'id': 7,
                'slug': 'serie-incesto',
                'title': 'Serie Incesto',
                'synopsis': '',
              },
            ],
          },
        ],
      };
    } else {
      // Genre list leg (catalogue data, devalue flat).
      body = {
        'nodes': [
          {
            'data': [
              null,
              'Incesto',
              'incesto',
              {'name': 1, 'slug': 2},
            ],
          },
        ],
      };
    }
    return ResponseBody.fromString(
      jsonEncode(body),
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
  const StreamingSource source = StreamingSource(
    kind: StreamingSourceKind.hentaila,
    name: 'HentaiLa',
    baseUrl: 'https://hentaila.com',
    nsfw: true,
  );

  test('§1126 genre slug: incest/incesto, unknown null', () {
    final List<StreamingEntry> genres = [
      const StreamingEntry(
        title: 'Incesto',
        url: 'https://hentaila.com/catalogo?genre=incesto',
        isFolder: true,
        nsfw: true,
      ),
    ];
    expect(hentaiLaGenreSlugForQuery('incest', genres), 'incesto');
    expect(hentaiLaGenreSlugForQuery('Incesto', genres), 'incesto');
    expect(hentaiLaGenreSlugForQuery('no-existe', genres), isNull);
  });

  test('§1126 empty title search retries genre incesto', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<StreamingEntry> entries = await searchStreamingSource(
      source,
      'incest',
      dio: dio,
    );
    expect(entries.single.title, 'Serie Incesto');
    expect(
      adapter.requests.any((u) => u.queryParameters['genre'] == 'incesto'),
      isTrue,
    );
  });

  test('§1126 no match is honest empty, not sign-in error', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    // search=zzz returns genre-list shape with no cards;
    // genre retry finds no slug, so empty, never throw.
    final List<StreamingEntry> entries = await searchStreamingSource(
      source,
      'zzz-sin-resultado',
      dio: dio,
    );
    expect(entries, isEmpty);
  });
}
