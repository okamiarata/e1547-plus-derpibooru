import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/hentaidb.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1385 (Okami 2027-01-01 13:38 CST, Android build
/// §1352–§1375): /api/comics Dio 403, api-hidden
/// error status=null standing=comics in ~95 ms,
/// api-hidden standing=home burned the caller's
/// 25 s, then ~8 /comics/<id> Dio 403 in one burst.
/// Enrichment's 8 workers were in flight before
/// the first 403 could break the §1337 circuit,
/// and no leg shared the wall the API leg had
/// just proven.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  final List<String> paths = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

String _rows(int n) => jsonEncode({
  'rows': [
    for (int i = 0; i < n; i++)
      {
        'k': 'book$i',
        't': 'Book $i',
        'c': '/cm/book$i/001.webp',
        'a': 'Artist $i',
      },
  ],
});

void main() {
  tearDown(() {
    websiteJsonFetcher = null;
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1385 enrich probes Dio once, never an 8x403 burst', () async {
    websiteJsonFetcher = null;
    websitePageScriptRunner = null;
    final _Adapter adapter = _Adapter((RequestOptions options) {
      if (options.uri.path == '/api/comics') {
        return ResponseBody.fromString(
          _rows(10),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      return ResponseBody.fromString('wall', 403);
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<dynamic> posts = await hentaiDbMangaSearch(dio);
    expect(posts, hasLength(10));
    // One probe detail read, not eight parallel 403s.
    expect(
      adapter.paths.where((String p) => p.startsWith('/comics/')),
      hasLength(1),
    );
  });

  test('§1385 walled Dio skipped, api-hidden warm-retries once', () async {
    // Wall armed by the probe above (same run): the
    // API leg must not re-prove it with a fresh Dio
    // 403, and a helper-not-running api-hidden error
    // retries once on the same standing.
    final _Adapter adapter = _Adapter(
      (RequestOptions options) => ResponseBody.fromString('wall', 403),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    int fetches = 0;
    final List<String> standings = [];
    websiteJsonFetcher =
        ({
          required String pageUrl,
          required String url,
          Map<String, String> headers = const {},
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async {
          fetches++;
          standings.add(pageUrl);
          if (fetches == 1) {
            throw UnsupportedError('The website helper is not running.');
          }
          return _rows(3);
        };
    websitePageScriptRunner = null;
    final List<dynamic> posts = await hentaiDbMangaSearch(dio);
    expect(posts, hasLength(3));
    expect(fetches, 2);
    expect(standings.toSet(), hasLength(1));
    expect(adapter.paths, isEmpty);
  });

  test('§1385 warm retry only for helper kinds', () {
    expect(hentaiDbHiddenWarmRetry(UnsupportedError('not running')), isTrue);
    expect(hentaiDbHiddenWarmRetry(StateError('already running')), isTrue);
    expect(
      hentaiDbHiddenWarmRetry(
        UnsupportedError('Website JSON fetch failed (error:status:403).'),
      ),
      isFalse,
    );
  });
}
