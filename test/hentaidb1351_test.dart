import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1351 (Okami 2026-12-31 21:04 CST, PC build
/// §1322–§1343 captura, seguimiento mañana): the
/// Streaming R34 folder answered Could not browse.
/// The same /api/r34 page in Manga (§1344 log) was
/// 59 galleries: the folder kept only v=1 rows of
/// one 60-row page, so a galleries-only page left
/// it empty into the wall message even with
/// animations behind it, and the /r34 listing
/// fallback carries no duration signal (§1009).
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

String _rows(int galleries, {bool clip = false}) => jsonEncode({
  'rows': [
    for (int i = 0; i < galleries; i++)
      {
        'k': 'g$i',
        't': 'Gallery $i',
        'h': '/r34/g$i',
        'c': '/cm/g$i/cover.webp',
        'v': 0,
      },
    if (clip)
      {
        'k': 'clip1',
        't': 'Clip One',
        'h': '/r34/clip1',
        'c': '/cm/clip1/cover.webp',
        'v': 1,
      },
  ],
});

void main() {
  test('§1351 R34 folder scans past a galleries-only page', () async {
    final _Fake fake = _Fake((options) {
      final String offset = options.uri.queryParameters['o'] ?? '0';
      return ResponseBody.fromString(
        offset == '0' ? _rows(60) : _rows(59, clip: true),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<HentaiDbCard> cards = await hentaiDbVideoSearch(
      dio,
      section: 'r34',
    );
    expect(cards.map((c) => c.title), ['Clip One']);
    expect(cards.single.face, HentaiDbFace.video);
    expect(fake.requests.map((r) => r.uri.queryParameters['o']), ['0', '60']);
  });

  test('§1351 short page ends the scan, mixed home stays one page', () async {
    final _Fake fake = _Fake(
      (options) => ResponseBody.fromString(
        options.uri.path == '/api/r34'
            ? _rows(3)
            : '<a href="/watch/ep1" title="Episode One">'
                  '<img src="/cm/e/cover.webp" alt="Episode One">23:00</a>',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<HentaiDbCard> folder = await hentaiDbVideoSearch(
      dio,
      section: 'r34',
    ).then((cards) => cards, onError: (Object _) => <HentaiDbCard>[]);
    expect(folder, isEmpty);
    // One scan page (short page ends it) plus the
    // single api-retry behind the loaded listing.
    expect(fake.requests.where((r) => r.uri.path == '/api/r34').length, 2);
    final String src = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(src, contains('final int scanPages = onlyR34 ? 5 : 1;'));
    expect(src, contains('outcome=scan pages='));
    expect(src, contains('listing=\${listing.length}'));
  });

  test('§1351 api row containers counted like the parser reads', () {
    expect(hentaiDbApiRows(_rows(2, clip: true)).length, 3);
    expect(hentaiDbApiRows('[{"t":"x"}]').length, 1);
    expect(hentaiDbApiRows('{"data":[{"t":"x"},{"t":"y"}]}').length, 2);
    expect(hentaiDbApiRows('{"nope":1}'), isEmpty);
  });

  test('§1351 api retry behind the loaded listing', () async {
    int apiCalls = 0;
    final _Fake fake = _Fake((options) {
      if (options.uri.path == '/api/r34') {
        apiCalls++;
        if (apiCalls == 1) return ResponseBody.fromString('walled', 403);
        return ResponseBody.fromString(
          _rows(1, clip: true),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      // Listing loads, but its cards carry pages, no
      // duration: fallback video cards = 0 (log
      // 2026-12-31 21:06 CST).
      return ResponseBody.fromString(
        '<a href="/r34/gal" title="Gallery One">'
        '<img src="/cm/y/cover.webp" alt="Gallery One">24 pages</a>',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    });
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<HentaiDbCard> cards = await hentaiDbVideoSearch(
      dio,
      section: 'r34',
    );
    expect(cards.map((c) => c.title), ['Clip One']);
    expect(fake.requests.map((r) => r.uri.path), [
      '/api/r34',
      '/r34',
      '/api/r34',
    ]);
    final String src = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(src, contains('outcome=api-retry cards='));
  });
}
