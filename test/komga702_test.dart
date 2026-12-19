import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  int status = 200;
  Object? body = {'content': <Object?>[], 'last': true, 'totalPages': 1};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§702 deleted boolean condition is isFalse, not is+value', () async {
    final _Fake fake = _Fake();
    final Dio dio = Dio()..httpClientAdapter = fake;
    await komgaSearchPage(
      dio,
      base: 'https://komga.example.com',
      apiKey: 'k',
      query: komgaSearchQuery(''),
    );
    final Map data = fake.requests.single.data as Map;
    final List allOf = (data['condition'] as Map)['allOf'] as List;
    expect(allOf, [
      {
        'deleted': {'operator': 'isFalse'},
      },
    ]);
    expect(fake.requests.single.headers['X-API-Key'], 'k');
    expect(fake.requests.single.uri.toString(), contains('/api/v1/books/list'));
  });

  test('§702 pasted API/login URL normalizes to server base', () {
    expect(
      normalizeKomgaServerUrl('https://komga.example.com/api/v1'),
      'https://komga.example.com',
    );
    expect(
      normalizeKomgaServerUrl('https://komga.example.com/komga/login'),
      'https://komga.example.com/komga',
    );
    expect(
      normalizeKomgaServerUrl('https://komga.example.com/komga'),
      'https://komga.example.com/komga',
    );
  });

  test('§702 400 surfaces Komga detail', () async {
    final _Fake fake = _Fake()
      ..status = 400
      ..body = {'message': 'Unknown operator'};
    final Dio dio = Dio()..httpClientAdapter = fake;
    await expectLater(
      komgaApi(
        dio,
        base: 'https://komga.example.com',
        apiKey: 'k',
        path: '/books/list',
        method: 'POST',
      ),
      throwsA(
        isA<KomgaException>().having(
          (e) => e.message,
          'message',
          contains('Unknown operator'),
        ),
      ),
    );
  });
}
