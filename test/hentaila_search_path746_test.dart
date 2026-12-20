import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §746 (Okami 2026-12-19 22:52 CST): in HentaiLa the
/// Search section already searches and plays; §745
/// must not break that path, and Home/Categories must
/// open and play the series exactly the same way.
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

ResponseBody _body(String text, {bool json = false}) => ResponseBody.fromString(
  text,
  200,
  headers: {
    Headers.contentTypeHeader: [
      if (json) 'application/json' else 'text/html; charset=utf-8',
    ],
  },
);

void main() {
  const StreamingSource source = StreamingSource(
    name: 'HentaiLa',
    kind: StreamingSourceKind.hentaila,
    baseUrl: 'https://hentaila.com',
    nsfw: true,
  );

  _Fake fake() => _Fake((options) {
    if (options.uri.path == '/catalogo/__data.json') {
      return _body(
        jsonEncode({
          'nodes': [
            {
              'data': [
                {'slug': 'wolf-series', 'title': 'Wolf Series', 'id': 5},
              ],
            },
          ],
        }),
        json: true,
      );
    }
    if (options.uri.path == '/media/wolf-series/1') {
      return _body(
        '<a href="/media/wolf-series/1">1</a> '
        '<a href="/media/wolf-series/2">2</a>',
      );
    }
    return _body('');
  });

  test('Search, Home and genre folder give the same playable entry', () async {
    final _Fake adapter = fake();
    final Dio dio = Dio()..httpClientAdapter = adapter;

    final List<StreamingEntry> searched = await searchStreamingSource(
      source,
      'wolf',
      dio: dio,
    );
    final List<StreamingEntry> home = await browseStreamingDefinedSection(
      source,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    final List<StreamingEntry> genre = await browseStreamingSource(
      source,
      path: 'https://hentaila.com/catalogo?genre=yuri',
      dio: dio,
    );

    const String playable = 'https://hentaila.com/media/wolf-series/1';
    expect(searched.single.url, playable);
    expect(home.single.url, playable);
    expect(genre.single.url, playable);
    // The URL Search plays is an embedded episode page.
    expect(isEpisodePageUrl(playable), isTrue);
  });

  test('series resolution reuses the Search route and episode URLs', () async {
    final _Fake adapter = fake();
    final Dio dio = Dio()..httpClientAdapter = adapter;

    final List<StreamingEntry> searched = await searchStreamingSource(
      source,
      'wolf',
      dio: dio,
    );
    final String key = streamingSeriesKey(searched.single);
    final List<StreamingEntry> episodes = await fetchHentaiLaSeriesEpisodes(
      source,
      key,
      dio: dio,
    );

    // Episode 1 is byte-identical to the entry Search
    // already plays; every episode opens the same way.
    expect(episodes.map((e) => e.url), [
      searched.single.url,
      'https://hentaila.com/media/wolf-series/2',
    ]);
    expect(episodes.every((e) => isEpisodePageUrl(e.url)), isTrue);

    // Resolution asked the catalogue exactly like
    // Search does: same endpoint, search=<title key>.
    final List<RequestOptions> catalogue = adapter.requests
        .where((r) => r.uri.path == '/catalogo/__data.json')
        .toList();
    expect(catalogue.length, 2);
    expect(catalogue.first.uri.queryParameters['search'], 'wolf');
    expect(catalogue.last.uri.queryParameters['search'], key);
  });
}
