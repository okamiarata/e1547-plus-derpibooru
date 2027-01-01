import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1340 (Okami 2026-12-31 19:52 CST, PC build
/// §1310–§1321 log): Video Home loaded 179 cards
/// but the R34 folder answered empty every entry —
/// api-dio 403, api-hidden error in ~15 ms standing
/// on the guest home, wall=true, cards=0. Comics
/// already stood on its own listing page (§1069);
/// r34/3d were the sisters left on home, and R34
/// had no listing-HTML fallback like 3D.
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

void main() {
  test('§1340 each API stands on its section page first', () {
    expect(hentaiDbApiStandings('/api/r34'), [
      'https://hentaidb.xyz/r34',
      'https://hentaidb.xyz/',
    ]);
    expect(hentaiDbApiStandings('/api/3d'), [
      'https://hentaidb.xyz/3d',
      'https://hentaidb.xyz/',
    ]);
    expect(hentaiDbApiStandings('/api/comics'), [
      'https://hentaidb.xyz/comics',
      'https://hentaidb.xyz/',
    ]);
  });

  test('§1340 api-hidden log names the refused status', () {
    expect(
      hentaiDbApiHiddenStatus(
        UnsupportedError('Website JSON fetch failed (error:status:403).'),
      ),
      403,
    );
    expect(hentaiDbApiHiddenStatus(StateError('bridge dead')), isNull);
    final String src = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(src, contains('outcome=api-error'));
    expect(src, contains('outcome=html-fallback'));
  });

  test('§1340 R34 folder falls back to listing HTML', () async {
    final _Fake fake = _Fake((options) {
      if (options.uri.path == '/api/r34') {
        return ResponseBody.fromString('walled', 403);
      }
      return ResponseBody.fromString(
        '<a href="/r34/abc" title="Clip One">'
        '<img src="/cm/x/cover.webp" alt="Clip One">1:23</a>'
        // Gallery card, no duration signal: never video.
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
    expect(cards.single.section, 'R34');
    expect(
      fake.requests.map((r) => r.uri.path),
      containsAllInOrder(['/api/r34', '/r34']),
    );
  });
}
