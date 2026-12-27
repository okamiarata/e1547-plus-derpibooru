import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1100 Hanimu Categories tag error (Okami
/// 2026-12-27 02:16 CST: «Da error al abrir un tag en
/// categories, con hanimu», «Aoi Kokuhaku» answering
/// «without episodes for this series in that
/// listing»): a standalone episode (series: null)
/// inside a tag listing was regrouped by title into a
/// group folder pointing at Home, and opening it
/// regrouped the Home listing, which does not contain
/// it. Hanimu listings already arrive grouped —
/// series folders plus playable standalone episodes —
/// and must paint as they arrived.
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
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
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

Map<String, Object?> _standalone() => {
  'slug': 'aoi-kokuhaku-1',
  'title': 'Aoi Kokuhaku',
  'series': null,
  'studio': {'slug': 'queen-bee', 'name': 'Queen Bee'},
  'tags': const ['yuri', 'large breasts'],
  'description': 'A grown-up confession.',
  'url': 'https://hanimu.tv/hentai/aoi-kokuhaku-1',
  'embed': {
    'url': 'https://hanimu.tv/embed/aoi-kokuhaku-1',
    'html': '<iframe/>',
  },
  'images': {'still': 'https://cdn.example/still.jpg'},
};

Map<String, Object?> _seriesEpisode() => {
  'slug': 'wolf-series-1',
  'title': 'Wolf Series Episode 1',
  'series': {'slug': 'wolf-series', 'name': 'Wolf Series', 'episode': 1},
  'studio': {'slug': 'queen-bee', 'name': 'Queen Bee'},
  'tags': const ['yuri'],
  'description': 'A grown-up wolf romance.',
  'url': 'https://hanimu.tv/hentai/wolf-series-1',
  'embed': {
    'url': 'https://hanimu.tv/embed/wolf-series-1',
    'html': '<iframe/>',
  },
  'images': {'cover': 'https://cdn.example/cover.jpg'},
};

void main() {
  const hanimu = StreamingSource(
    name: 'Hanimu',
    kind: StreamingSourceKind.hanimu,
    baseUrl: 'https://hanimu.tv',
    nsfw: true,
  );

  test('§1100 a tag listing keeps standalone episodes playable', () async {
    final _Fake fake = _Fake(
      (options) => _json({
        'total': 2,
        'limit': 60,
        'offset': 0,
        'next': null,
        'items': [_standalone(), _seriesEpisode()],
      }),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;

    final List<StreamingEntry> entries = await browseStreamingSource(
      hanimu,
      path: hanimuTagFolder('yuri').url,
      dio: dio,
    );
    expect(fake.requests.single.uri.queryParameters['tag'], 'yuri');
    expect(entries, hasLength(2));
    // The standalone episode stays a playable entry
    // carrying the official embed — never a folder.
    expect(entries.first.title, 'Aoi Kokuhaku');
    expect(entries.first.isFolder, isFalse);
    expect(
      entries.first.url,
      'https://hanimu.tv/embed/aoi-kokuhaku-1?controls=0',
    );
    // Its series neighbour stays a series folder.
    expect(entries.last.isFolder, isTrue);
    expect(entries.last.url, 'fluffy-hanimu://series/wolf-series');
  });

  test('§1100 widget paints Hanimu listings as they arrived', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    final int start = widget.indexOf('Future<List<StreamingEntry>> '
        '_folderLevelEntries(');
    final int end = widget.indexOf('_seriesEpisodesRaw()', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final String body = widget.substring(start, end);
    // Series-level and searching Hanimu listings pass
    // through raw instead of regrouping by title.
    expect(body, contains('StreamingSourceKind.hanimu'));
    expect(body, contains('StreamingFolderLevel.series'));
    expect(body, contains('searching'));
    // A leftover title group folder resolves through
    // catalogue search, never by regrouping Home.
    final int rawStart = widget.indexOf(
      'Future<List<StreamingEntry>> _seriesEpisodesRaw()',
    );
    final int rawEnd = widget.indexOf('_personalEntries({', rawStart);
    expect(rawStart, greaterThanOrEqualTo(0));
    expect(rawEnd, greaterThan(rawStart));
    final String raw = widget.substring(rawStart, rawEnd);
    expect(raw, contains('StreamingSourceKind.hanimu'));
    expect(raw, contains('searchStreamingSource'));
  });
}
