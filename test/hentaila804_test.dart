// §804: HentaiLa catalogue pagination (Okami
// 2026-12-20: categories did not keep loading).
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
    final String page = options.uri.queryParameters['page'] ?? '1';
    if (page == '3') {
      return ResponseBody.fromString(
        jsonEncode({'nodes': []}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'nodes': [
          {
            'data': [
              {
                'id': page == '2' ? 22 : 11,
                'slug': 'serie-pagina-$page',
                'title': 'Serie pagina $page',
                'synopsis': '',
              },
            ],
          },
        ],
      }),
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

  test('§804 query: genre folder, home, search, none', () {
    expect(
      hentaiLaCatalogueQueryFor(
        mode: StreamingBrowseMode.newStreams,
        path: 'https://hentaila.com/catalogo?genre=futanari&page=3',
      ),
      {'genre': 'futanari'},
    );
    expect(
      hentaiLaCatalogueQueryFor(mode: StreamingBrowseMode.newStreams),
      {'order': 'latest_added'},
    );
    expect(
      hentaiLaCatalogueQueryFor(mode: StreamingBrowseMode.popular),
      {'order': 'score'},
    );
    expect(
      hentaiLaCatalogueQueryFor(
        mode: StreamingBrowseMode.newStreams,
        searchQuery: 'algo',
      ),
      {'search': 'algo'},
    );
    expect(
      hentaiLaCatalogueQueryFor(mode: StreamingBrowseMode.categories),
      isNull,
    );
    expect(
      hentaiLaCatalogueQueryFor(mode: StreamingBrowseMode.random),
      isNull,
    );
  });

  test('§804 page 2 asks page=2; empty page ends', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<StreamingEntry> page2 =
        await browseHentaiLaCataloguePage(
          source,
          query: const {'genre': 'futanari'},
          page: 2,
          dio: dio,
        );
    expect(page2.single.title, 'Serie pagina 2');
    expect(
      adapter.requests.single.queryParameters['genre'],
      'futanari',
    );
    expect(adapter.requests.single.queryParameters['page'], '2');
    final List<StreamingEntry> page3 =
        await browseHentaiLaCataloguePage(
          source,
          query: const {'genre': 'futanari'},
          page: 3,
          dio: dio,
        );
    expect(page3, isEmpty);
  });
}
