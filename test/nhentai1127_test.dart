// §1127: nhentai plain search «incest» answered 3
// posts + «No more posts» (Okami 2026-12-28).
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(int id) => {
  'id': id,
  'english_title': 'Gallery $id [English]',
  'thumbnail': 'galleries/$id/thumb.webp',
  'thumbnail_width': 250,
  'thumbnail_height': 350,
  'num_favorites': 1,
  'tag_ids': <int>[],
};

class _Adapter implements HttpClientAdapter {
  final List<Uri> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    final String query = options.uri.queryParameters['query'] ?? '';
    final int page =
        int.tryParse(options.uri.queryParameters['page'] ?? '') ?? 1;
    final List<Map<String, dynamic>> rows;
    if (query.contains('tag:"incest"')) {
      rows = page == 1
          ? [for (int i = 0; i < 25; i++) _row(1000 + i)]
          : [for (int i = 0; i < 25; i++) _row(2000 + i)];
    } else if (query.contains('tag:"wolf tales"')) {
      rows = [_row(3000)];
    } else if (query.startsWith('wolf')) {
      rows = [_row(3001), _row(3002)];
    } else {
      // Plain title-word leg: the 3-post answer.
      rows = [_row(1), _row(2), _row(3)];
    }
    return ResponseBody.fromString(
      jsonEncode({'result': rows}),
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
  test('§1127 plain phrase and tag route, field search untouched', () {
    expect(nhentaiPlainSearchPhrase('incest'), 'incest');
    expect(nhentaiPlainSearchPhrase('full_color'), 'full color');
    expect(nhentaiPlainSearchPhrase('tag:incest'), isNull);
    expect(nhentaiPlainSearchPhrase('title:"incest"'), isNull);
    expect(nhentaiPlainSearchPhrase('order:rank'), isNull);
    expect(nhentaiPlainSearchPhrase('loli'), isNull);
    final route = nhentaiTagRetryRoute('incest order:rank', 2)!;
    expect(route.query['query'], contains('tag:"incest"'));
    expect(route.query['query'], contains('-lolicon'));
    expect(route.query['page'], 2);
    expect(route.query['sort'], 'popular');
    expect(nhentaiTagRetryRoute('tag:incest', 1), isNull);
    expect(
      nhentaiListRawCount({
        'result': [1, 2, 3],
      }),
      3,
    );
  });

  test('§1127 short plain page retries tag and pages follow it', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Post> page1 = await nhentaiSearch(dio, tags: 'incest');
    expect(page1, hasLength(25));
    expect(page1.first.id, 1000);
    final List<Post> page2 = await nhentaiSearch(dio, tags: 'incest', page: 2);
    expect(page2, hasLength(25));
    expect(page2.first.id, 2000);
    // Page 2 went straight to the tag route: no plain
    // title leg after the remembered decision.
    final List<String> queries = [
      for (final Uri uri in adapter.requests)
        uri.queryParameters['query'] ?? '',
    ];
    expect(queries.where((q) => q.startsWith('incest')), hasLength(1));
    expect(queries.where((q) => q.contains('tag:"incest"')), hasLength(2));
  });

  test('§1127 tag retry answering no more keeps the plain list', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Post> posts = await nhentaiSearch(dio, tags: 'wolf tales');
    expect(posts.map((p) => p.id), [3001, 3002]);
  });
}
