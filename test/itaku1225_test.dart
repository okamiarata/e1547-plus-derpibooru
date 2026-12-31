import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1225 (Okami 2026-12-30 14:49 CST, PC build
/// §1190–§1221): «itaku ya no carga con sesión» —
/// Home All Failed 400 signed-in.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.failPosts);

  final bool failPosts;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    ResponseBody json(Object body, int status) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
    if (options.uri.path.endsWith('/api/posts/')) {
      if (failPosts) return json({'detail': 'bad'}, 400);
      return json({'links': {}, 'results': []}, 200);
    }
    return json({
      'links': {},
      'results': [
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
            {'name': 'canine'},
          ],
        },
      ],
    }, 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('home query is the proven API shape, no empty filters', () {
    final Map<String, Object?> params = itakuImagesQueryParams(
      itakuSearchQuery(''),
      pageSize: 30,
    );
    expect(params['date_range'], '');
    expect(params['ordering'], '-date_added');
    expect(params.containsKey('is_video'), isFalse);
    // §1276 HAR shape supersedes the omitted-empties guess.
    expect(params['text'], '');
    expect(params['by_following'], 'false');
    expect(params['liked_status'], '');
    expect(params['use_blacklist'], 'true');
    expect(params['maturity_rating'], ['SFW', 'Questionable', 'NSFW']);
    expect(params['visibility'], ['PUBLIC']);
    final Map<String, Object?> video = itakuImagesQueryParams(
      itakuSearchQuery('type:video'),
      pageSize: 30,
    );
    expect(video['is_video'], 'true');
  });

  test('text leg same proven shape, owner only resolved', () {
    final Map<String, Object?> params = itakuPostsQueryParams(
      itakuSearchQuery('').asTextPosts(),
      pageSize: 30,
    );
    expect(params['date_range'], '');
    expect(params.containsKey('by_following'), isFalse);
    expect(params.containsKey('owner'), isFalse);
    expect(
      itakuPostsQueryParams(
        itakuSearchQuery('user:someone').asTextPosts(),
        pageSize: 30,
        ownerId: 9,
      )['owner'],
      9,
    );
  });

  test('one All leg 400 never kills Home', () async {
    final _Adapter adapter = _Adapter(true);
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final ItakuSearchPage page = await itakuSearchPage(
      dio,
      itakuSearchQuery(''),
    );
    expect(page.posts.map((post) => post.id), [7]);
    // No request carried the §1192 400 shape (UI-label
    // date_range); §1276 HAR proves text='' is site shape.
    for (final RequestOptions request in adapter.requests) {
      expect(request.uri.queryParameters['date_range'], '');
      expect(request.uri.queryParameters['text'], '');
    }
  });

  test('feed failure logs outcome/status, never silent', () {
    // §1225 enmienda log 2026-12-30 14:50 CST: session
    // ready, no ItakuFeed line, no Dio Itaku 400 — the
    // failure path rethrew without a trace.
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(
      RegExp(
        r"'outcome': 'failed',\s+'status': e\.status",
      ).allMatches(client).length,
      greaterThanOrEqualTo(2),
    );
  });
}
