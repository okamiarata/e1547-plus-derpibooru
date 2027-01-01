import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1255 (Okami 2026-12-30 19:20 CST): text-only posts
/// in Gallery Home = main feed, not Images feed.
/// Enmienda 19:23 CST: Home = Images section, Newest
/// ordering, maturity rating including NSFW.
/// Enmienda 19:24 CST: Hot = same Images section,
/// Trending ordering, same maturity, never Feed.
class _Adapter implements HttpClientAdapter {
  final List<String> paths = [];
  final List<Map<String, dynamic>> queries = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    queries.add(options.queryParameters);
    final bool text = options.uri.path.endsWith('/api/posts/');
    return ResponseBody.fromString(
      jsonEncode({
        'links': {},
        'results': text
            ? [
                {
                  'id': 205846,
                  'title': 'text only',
                  'content': 'hello',
                  'owner': 1,
                  'owner_username': 'someone',
                  'date_added': '2026-12-30T00:00:00Z',
                  'maturity_rating': 'Questionable',
                  'tags': [
                    {'name': 'kinky'},
                  ],
                },
              ]
            : [
                {
                  'id': 7,
                  'title': 'wolf',
                  'image': 'https://itaku.ee/x.jpg',
                  'image_sm': 'https://itaku.ee/x_sm.jpg',
                  'width': 400,
                  'height': 400,
                  'owner': 1,
                  'owner_username': 'someone',
                  'date_added': '2026-12-30T00:00:00Z',
                  'maturity_rating': 'SFW',
                  'tags': [
                    {'name': 'wolf'},
                  ],
                },
              ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('home/all never reads text leg, reading does', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final ItakuSearchPage home = await itakuSearchPage(
      dio,
      itakuSearchQuery(''),
    );
    expect(home.posts.map((p) => p.id), [7]);
    expect(adapter.paths.any((p) => p.endsWith('/api/posts/')), isFalse);
    expect(adapter.paths.any((p) => p.contains('/api/feed')), isFalse);
    // Enmienda 19:23: Images section + Newest + NSFW
    // rating, All chip carries no is_video filter so
    // images and videos both paint.
    expect(adapter.paths.first, endsWith('/api/galleries/images/'));
    final Map<String, dynamic> homeQuery = adapter.queries.first;
    expect(homeQuery['ordering'], '-date_added');
    expect(
      homeQuery['maturity_rating'],
      containsAll(<String>['SFW', 'Questionable', 'NSFW']),
    );
    expect(homeQuery.containsKey('is_video'), isFalse);
    expect(homeQuery['by_following'], 'false'); // §1276 HAR shape
    // Enmienda 19:24: app Hot sends order:rank; it
    // must read Images Trending (-hotness_score, §1322) with
    // NSFW maturity, never Feed/text leg, and All
    // chip keeps images+videos (no is_video).
    final int beforeHot = adapter.paths.length;
    final ItakuSearchPage hot = await itakuSearchPage(
      dio,
      itakuSearchQuery('order:rank'),
    );
    expect(hot.posts.map((p) => p.id), [7]);
    expect(adapter.paths[beforeHot], endsWith('/api/galleries/images/'));
    final Map<String, dynamic> hotQuery = adapter.queries[beforeHot];
    expect(hotQuery['ordering'], '-hotness_score');
    expect(
      hotQuery['maturity_rating'],
      containsAll(<String>['SFW', 'Questionable', 'NSFW']),
    );
    expect(hotQuery.containsKey('is_video'), isFalse);
    expect(
      adapter.paths.skip(beforeHot).any((p) => p.endsWith('/api/posts/')),
      isFalse,
    );
    expect(
      adapter.paths.skip(beforeHot).any((p) => p.contains('/api/feed')),
      isFalse,
    );
    final ItakuSearchPage reading = await itakuSearchPage(
      dio,
      itakuSearchQuery('type:reading'),
    );
    expect(reading.posts.single.id, -205846);
    expect(adapter.paths.any((p) => p.endsWith('/api/posts/')), isTrue);
  });
}
