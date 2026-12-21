import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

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
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

PostClient _client(Dio dio) {
  final Identity identity = Identity(
    id: 1,
    host: 'https://toonkotsu.com',
    username: '',
    headers: null,
  );
  return PostClient(
    dio: dio,
    pools: PoolClient(dio: dio, identity: identity),
    traits: ValueNotifier(
      const Traits(
        id: 1,
        userId: null,
        denylist: [],
        homeTags: '',
        avatar: null,
        perPage: null,
      ),
    ),
    identity: identity,
  );
}

// §846 HAR toonkotsu-home (Okami 2026-12-21 12:31
// CST): `GET /api/latest?page=N` answers 100 titles
// as {items:[{manga,chapters,more}],total:null,
// page:N,pages:null,updates:[same items]}.
Map<String, dynamic> _item(String code, String title, int chapter) => {
  'manga': {
    'id': code,
    'title': title,
    'altTitle': null,
    'cover': 'abc.jpg',
    'status': 'ongoing',
    'year': 2024,
    'rating': 6.5,
    'follows': 71,
    'authors': ['Author One'],
    'artists': [],
    'originalLanguage': 'ko',
    'demographic': null,
    'chapters': chapter,
    'publisher': null,
    'updatedAt': '2026-12-21T12:00:00Z',
    'addedAt': '2026-11-07T19:45:58Z',
    'tagNames': ['Romance'],
  },
  'chapters': [
    {
      'id': '$code~x~tok~ch000$chapter',
      'volume': null,
      'number': '$chapter',
      'title': null,
      'pages': 40,
      'date': '2026-12-21T12:00:00Z',
      'groups': ['Grp'],
      'external': false,
    },
  ],
  'more': 0,
};

String _latestPage(int page, List<Map<String, dynamic>> items) => jsonEncode({
  'items': items,
  'total': null,
  'page': page,
  'pages': null,
  'updates': items,
});

ResponseBody _json(String body, [int status = 200]) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

void main() {
  test('§846 api/latest parser: items once, newest chapter', () {
    final List<Post> posts = toonkotsuLatestApiPosts(
      jsonDecode(
        _latestPage(1, [
          _item('wtaf9vhae', 'The Magic Key', 14),
          _item('wtaf9vhae', 'Dup', 14),
          _item('wother123', 'Other One', 2),
        ]),
      ),
    );
    expect(posts, hasLength(2));
    expect(posts.first.description.split('\n').first, 'The Magic Key');
    expect(posts.first.description, contains('Latest: Chapter 14 · Grp'));
    expect(
      posts.first.preview,
      'https://img.toonkotsu.com/api/cover/wtaf9vhae/abc.jpg?s=512',
    );
    expect(toonkotsuLatestApiPosts('<html>shell</html>'), isEmpty);
    expect(toonkotsuLatestApiPosts(null), isEmpty);
  });

  // §846: Home reads /api/latest first (HAR shape:
  // Accept */*, Referer /latest), never the RSC
  // document; app pages slice the 100-title answer
  // without skipping or repeating titles.
  test('§846 Home slices api/latest across app pages', () async {
    final _Fake fake = _Fake((options) {
      if (options.path.contains('/api/latest')) {
        final int page =
            int.tryParse('${options.queryParameters['page']}') ?? 1;
        return _json(
          page == 1
              ? _latestPage(1, [
                  _item('waaaaaaaa1', 'First', 3),
                  _item('wbbbbbbbb2', 'Second', 2),
                  _item('wcccccccc3', 'Third', 1),
                ])
              : _latestPage(page, const []),
        );
      }
      return ResponseBody.fromString('<html>shell</html>', 200);
    });
    final Dio dio = Dio()..httpClientAdapter = fake;
    final PostClient client = _client(dio);
    final List<Post> page1 = await client.page(page: 1, limit: 2);
    final List<Post> page2 = await client.page(page: 2, limit: 2);
    expect(page1.map((post) => post.description.split('\n').first), [
      'First',
      'Second',
    ]);
    expect(page2.map((post) => post.description.split('\n').first), ['Third']);
    expect(
      fake.requests.where((r) => r.path.contains('/api/latest')),
      hasLength(2),
    );
    expect(
      fake.requests.where((r) => r.path.endsWith('toonkotsu.com/latest')),
      isEmpty,
    );
    final RequestOptions first = fake.requests.first;
    expect(first.headers['Accept'], '*/*');
    expect(first.headers['Referer'], 'https://toonkotsu.com/latest');
  });

  // §846: when /api/latest refuses (the HAR document
  // answered 503), the RSC payload still rescues
  // Home before the browse fallback.
  test('§846 api/latest refusal falls back to RSC Latest', () async {
    const String rsc =
        '18:["\$","\$L24",null,{"first":'
        '[{"manga":{"id":"wtaf9vhae","title":"The Magic Key",'
        '"cover":"abc.jpg","status":"ongoing","rating":null,'
        '"authors":[],"artists":[],"tagNames":["Romance"]},'
        '"chapters":[],"more":0}]}]';
    final _Fake fake = _Fake((options) {
      if (options.path.contains('/api/latest')) {
        return _json('{"error":"busy"}', 503);
      }
      if (options.path.endsWith('/latest')) {
        return ResponseBody.fromString(rsc, 200);
      }
      return ResponseBody.fromString('<html>shell</html>', 200);
    });
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<Post> posts = await _client(dio).page(page: 1, limit: 30);
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('The Magic Key'));
  });
}
