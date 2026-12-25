import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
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
  test('§1002 pool carries saved session any cookie case', () async {
    registerToonkotsuRef(
      toonkotsuPoolId('wtest1002'),
      const ToonkotsuRef(kind: 'pool', code: 'wtest1002', title: 'Test Manga'),
    );
    final _Fake fake = _Fake((options) {
      // Guest (no session cookie) hits the bot check;
      // the saved session answers the series.
      final String cookie = '${options.headers['cookie'] ?? ''}';
      if (!cookie.contains('session=')) {
        return ResponseBody.fromString('blocked', 403);
      }
      return ResponseBody.fromString(
        jsonEncode({
          'series': {
            'code': 'wtest1002',
            'title': 'Test Manga',
            'rating': 'safe',
          },
          'chapters': [
            {'id': 'ch1', 'number': 1, 'title': 'Start'},
            {'id': 'ch2', 'number': 2, 'title': 'Next'},
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    final Dio dio = Dio()..httpClientAdapter = fake;
    final Identity identity = Identity(
      id: 1,
      host: 'https://toonkotsu.com',
      username: 'okamiarata',
      // §926 shape: saved with capitalised key.
      headers: const {'Cookie': 'session=saved'},
    );
    final Pool pool = await PoolClient(
      dio: dio,
      identity: identity,
    ).get(id: toonkotsuPoolId('wtest1002'));
    expect(pool.postCount, 2);
    expect(fake.requests.first.headers['cookie'], contains('session=saved'));
  });
}
