import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1099 Hanimu Home cut short (Okami 2026-12-27
/// 02:13 CST): the grouped first catalogue page was
/// the whole Home because Hanimu was missing from the
/// scroll-pagination sources, even though its defined
/// section already answered page > 1 by offset.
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

Map<String, Object?> _video(String slug) => {
  'slug': slug,
  'title': 'Series $slug',
  'series': {'slug': slug, 'name': 'Series $slug', 'episode': 1},
  'studio': {'slug': 'queen-bee', 'name': 'Queen Bee'},
  'tags': const ['wolf'],
  'description': 'A grown-up wolf romance.',
  'url': 'https://hanimu.tv/videos/$slug',
  'embed': {'url': 'https://hanimu.tv/embed/$slug', 'html': '<iframe/>'},
  'images': {'cover': 'https://cdn.example/cover.jpg'},
};

void main() {
  const hanimu = StreamingSource(
    name: 'Hanimu',
    kind: StreamingSourceKind.hanimu,
    baseUrl: 'https://hanimu.tv',
    nsfw: true,
  );

  test('§1099 Home/Hot page 2 asks the catalogue by offset', () async {
    final _Fake fake = _Fake(
      (options) => _json({
        'total': 3911,
        'limit': 60,
        'offset': 60,
        'next': 'https://hanimu.tv/api/v1/videos?offset=120',
        'items': [_video('page-two-series')],
      }),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;

    final List<StreamingEntry> home = await browseStreamingDefinedSection(
      hanimu,
      StreamingBrowseMode.newStreams,
      dio: dio,
      page: 2,
    );
    expect(home.map((e) => e.title), ['Series page-two-series']);
    expect(fake.requests.single.uri.queryParameters['offset'], '60');
    expect(fake.requests.single.uri.queryParameters['sort'], 'latest');

    final List<StreamingEntry> hot = await browseStreamingDefinedSection(
      hanimu,
      StreamingBrowseMode.popular,
      dio: dio,
      page: 3,
    );
    expect(hot, hasLength(1));
    expect(fake.requests.last.uri.queryParameters['offset'], '120');
    expect(fake.requests.last.uri.queryParameters['sort'], 'popular');
  });

  test('§1099 widget scroll-paginates Hanimu Home/Hot', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    final int start = widget.indexOf('bool get _harSourcePaginates');
    final int end = widget.indexOf('Future<void> _loadMoreCatalogue()');
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final String gate = widget.substring(start, end);
    expect(gate, contains('StreamingSourceKind.hanimu'));
    expect(gate, contains('StreamingBrowseMode.newStreams'));
    expect(gate, contains('StreamingBrowseMode.popular'));
  });
}
