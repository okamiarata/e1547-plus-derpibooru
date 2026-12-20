import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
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

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websiteJsonFetcher = null;
  });

  test('§810 MangaDex refresh sends documented {token} body', () async {
    final _Fake fake = _Fake(
      (_) => ResponseBody.fromString(
        jsonEncode({
          'token': {'session': 'new-session', 'refresh': 'new-refresh'},
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;
    final String? session = await mangaDexRenewSession(dio, 'saved-refresh');
    expect(session, 'new-session');
    expect(fake.requests.single.data, {'token': 'saved-refresh'});
  });

  test('§811 ToonKotsu Home bot check reads via WebView', () async {
    websiteDocumentReader = ({required host, required url}) async {
      expect(url, 'https://toonkotsu.com/latest');
      return '<html><script>18:["\$","\$L24",null,{"first":'
          '[{"manga":{"id":"wtaf9vhae","title":"The Magic Key",'
          '"cover":"abc.jpg","status":"ongoing","rating":null,'
          '"follows":71,"authors":[],"artists":[],'
          '"updatedAt":"2026-12-18T12:40:44Z","tagNames":["Romance"]},'
          '"chapters":[],"more":0}]}]</script></html>';
    };
    final _Fake fake = _Fake((_) => ResponseBody.fromString('blocked', 403));
    final Dio dio = Dio()..httpClientAdapter = fake;
    final Identity identity = Identity(
      id: 1,
      host: 'https://toonkotsu.com',
      username: '',
      headers: null,
    );
    final PostClient client = PostClient(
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
    final List<Post> posts = await client.page(page: 1, limit: 30);
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('The Magic Key'));
  });
}
