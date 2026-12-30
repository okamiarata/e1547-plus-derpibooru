import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/hentaidb.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1120 (Okami 2026-12-27 18:11-18:12 CST, build
/// §1098-§1119 phone): HentaiDB Categories folders
/// stopped loading new cards on scroll («al scrolear
/// dejan de cargar nuevas», worst in R34) and the R34
/// cards that did load painted placeholders without
/// thumbnails. HentaiDB was missing from the scroll
/// pagination gate and its opened folder carries a
/// path the gate excluded; the Streaming grids also
/// requested thumbnails bare, without the §1106
/// media headers, so the host walled them.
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

void main() {
  const source = StreamingSource(
    name: 'HentaiDB',
    kind: StreamingSourceKind.hentaiDb,
    baseUrl: 'https://hentaidb.xyz',
    nsfw: true,
  );

  test('§1120 R34 folder page 2 asks /api/r34 by offset, cover kept', () async {
    final _Fake fake = _Fake(
      (options) => _json({
        'total': 500,
        'rows': [
          {
            'k': 'x9',
            't': 'Page Two Clip',
            'a': 'Artist',
            'c': '/cm/x9/cover.webp',
            'h': '/r34/bbb',
            'v': 1,
          },
          // Cover field empty: derived from k, never a
          // bare placeholder (§1120).
          {'k': 'y1', 't': 'No Cover Clip', 'h': '/r34/ccc', 'v': 1},
          // Gallery row and prohibited title never show.
          {'k': 'g1', 't': 'Gallery', 'h': '/r34/ddd', 'v': 0},
          {'k': 'z1', 't': 'loli clip', 'h': '/r34/eee', 'v': 1},
        ],
      }),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<StreamingEntry> page = await browseHentaiDbListingPage(
      source,
      dio: dio,
      path: 'fluffy-hentaidb://categories/r34',
      page: 2,
    );
    expect(fake.requests.single.uri.path, '/api/r34');
    expect(fake.requests.single.uri.queryParameters['o'], '60');
    expect(page.map((e) => e.title), ['Page Two Clip', 'No Cover Clip']);
    // §1209: grid thumbnail is the /i/320/ form.
    expect(
      page.first.thumbnailUrl,
      'https://hentaidb.xyz/i/320/cm/x9/cover.webp',
    );
    expect(
      page.last.thumbnailUrl,
      'https://hentaidb.xyz/i/320/cm/y1/cover.webp',
    );
    // Guest only: no cookie rides the listing request.
    expect(
      fake.requests.single.headers.keys.map((k) => k.toLowerCase()),
      isNot(contains('cookie')),
    );
  });

  test('§1120 3D folder page 3 asks /api/3d by offset', () async {
    final _Fake fake = _Fake(
      (options) => _json({
        'rows': [
          {'id': 'MwSWnO2X', 't': 'Clip Three', 'p': '/i/3d/clip.jpg', 'v': 1},
        ],
      }),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<StreamingEntry> page = await browseHentaiDbListingPage(
      source,
      dio: dio,
      path: 'fluffy-hentaidb://categories/3d',
      page: 3,
    );
    expect(fake.requests.single.uri.path, '/api/3d');
    expect(fake.requests.single.uri.queryParameters['o'], '120');
    expect(page.single.url, 'https://hentaidb.xyz/3d/MwSWnO2X');
    expect(page.single.thumbnailUrl, 'https://hentaidb.xyz/i/3d/clip.jpg');
  });

  test('§1120 Anime H folder page 2 asks the listing page/offset', () async {
    final _Fake fake = _Fake(
      (options) => ResponseBody.fromString(
        '<html><body><a href="/s/abc123">'
        '<img src="/i/320/series.jpg" alt="Series Two"></a></body></html>',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      ),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<HentaiDbCard> cards = await hentaiDbVideoSearch(
      dio,
      section: 'anime',
      page: 2,
    );
    expect(fake.requests.first.uri.queryParameters['page'], '2');
    expect(fake.requests.first.uri.queryParameters['o'], '60');
    expect(cards.map((c) => c.path), contains('/s/abc123'));
  });

  test('§1120 empty scroll page is the honest end, not the wall', () async {
    final _Fake fake = _Fake((options) => _json({'rows': const []}));
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<StreamingEntry> page = await browseHentaiDbListingPage(
      source,
      dio: dio,
      path: 'fluffy-hentaidb://categories/r34',
      page: 9,
    );
    expect(page, isEmpty);
  });

  test('§1120 widget gate + thumbnail headers wired', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('_hentaiDbPaginates'));
    expect(widget, contains('browseHentaiDbListingPage'));
    // Folder tile, episode/R34/3D card and placeholder
    // avatar all carry the shared media headers.
    expect(
      'headers: mediaHttpHeaders('.allMatches(widget).length,
      greaterThanOrEqualTo(4),
    );
    // References keep their routes: pagination only
    // adds HentaiDB, no other kind enters the gate.
    final String gate = widget.substring(
      widget.indexOf('bool get _hentaiDbPaginates'),
      widget.indexOf('bool get _harSourcePaginates'),
    );
    expect(gate, isNot(contains('StreamingSourceKind.twitch')));
    expect(gate, isNot(contains('StreamingSourceKind.picarto')));
  });
}
