import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/hentaidb.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1402 (Okami 2027-01-01 15:27 CST, Android build
/// §1376–§1394): api-hidden standing=comics and
/// standing=home each timed out at 40 s, the sorted
/// listing hidden leg a third 40 s, then plain Dio
/// /comics answered 60 posts in ~0.3 s and enrich
/// burst Dio detail 403s. A hidden timeout is the
/// host/queue, not the standing.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<String> paths = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add('${options.uri.path}?${options.uri.query}');
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

String _rows(int n) => jsonEncode({
  'rows': [
    for (int i = 0; i < n; i++)
      {'k': 'book$i', 't': 'Book $i', 'c': '/cm/book$i/001.webp'},
  ],
});

void main() {
  tearDown(() {
    websiteJsonFetcher = null;
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1402 enrich Dio fan-out is 3 workers, never 8', () async {
    int inFlight = 0;
    int maxInFlight = 0;
    final _Adapter adapter = _Adapter((RequestOptions options) async {
      if (options.uri.path == '/api/comics') {
        return ResponseBody.fromString(_rows(10), 200);
      }
      inFlight++;
      maxInFlight = inFlight > maxInFlight ? inFlight : maxInFlight;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      inFlight--;
      return ResponseBody.fromString('<h1>Book</h1>', 200);
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<dynamic> posts = await hentaiDbMangaSearch(dio);
    expect(posts, hasLength(10));
    expect(maxInFlight, lessThanOrEqualTo(3));
    expect(maxInFlight, greaterThan(1));
  });

  test('§1402 hidden timeout skips repeat listing legs', () async {
    int fetches = 0;
    int reads = 0;
    websiteJsonFetcher =
        ({
          required String pageUrl,
          required String url,
          Map<String, String> headers = const {},
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async {
          fetches++;
          throw TimeoutException('hidden leg');
        };
    websiteDocumentReader =
        ({
          required String host,
          required String url,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async {
          reads++;
          throw TimeoutException('hidden leg');
        };
    websitePageScriptRunner = null;
    final _Adapter adapter = _Adapter((RequestOptions options) async {
      // Plain /comics answers; api + sorted listing wall.
      if (options.uri.path == '/comics' && options.uri.query.isEmpty) {
        return ResponseBody.fromString(
          '<a href="/comics/plain1" title="Plain One">'
          '<img src="/cm/plain1/001.webp" alt="Plain One"></a>'
          '<a href="/comics/plain2" title="Plain Two">'
          '<img src="/cm/plain2/001.webp" alt="Plain Two"></a>',
          200,
        );
      }
      return ResponseBody.fromString('wall', 403);
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<dynamic> posts = await hentaiDbMangaSearch(dio);
    expect(posts, hasLength(2));
    // One api-hidden timeout only: no home standing
    // repeat, no sorted-listing hidden leg behind it.
    expect(fetches, 1);
    expect(reads, 0);
    expect(hentaiDbHiddenTimeout(TimeoutException('x')), isTrue);
    expect(hentaiDbHiddenTimeout(StateError('x')), isFalse);
  });
}
