import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final Object? Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(handler(options)),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(String base, _Adapter adapter) =>
    Dio(BaseOptions(baseUrl: base))..httpClientAdapter = adapter;

void main() {
  test('§962 operator prefix kept, incl +', () {
    expect(splitMetatagTerm('+mind').prefix, '+');
    expect(splitMetatagTerm('-mind').prefix, '-');
    expect(splitMetatagTerm('~mind').prefix, '~');
    expect(splitMetatagTerm('+mind').value, 'mind');
  });

  test('§962 MangaDex real taxonomy, non-booru honest empty', () async {
    final adapter = _Adapter(
      (_) => {
        'data': [
          {
            'attributes': {
              'name': {'en': 'Mind Games'},
              'group': 'theme',
            },
          },
          {
            'attributes': {
              'name': {'en': 'Romance'},
              'group': 'genre',
            },
          },
        ],
      },
    );
    final tags = await TagClient(
      dio: _dio('https://mangadex.org', adapter),
    ).autocomplete(search: 'mind');
    expect(tags.map((t) => t.name), ['mind_games']);
    expect(adapter.requests.single.uri.host, 'api.mangadex.org');

    final ng = _Adapter((_) => throw StateError('must not request'));
    expect(
      await TagClient(
        dio: _dio('https://www.newgrounds.com', ng),
      ).autocomplete(search: 'wolf'),
      isEmpty,
    );
    expect(ng.requests, isEmpty);
  });

  test('§962 Kurosearch suggestions from 2 chars, up to 8', () async {
    final adapter = _Adapter(
      (_) => [
        for (int i = 0; i < 10; i++)
          {'id': i, 'name': 'mind_$i', 'count': 100 - i, 'type': 0},
      ],
    );
    final tags = await TagClient(
      dio: _dio('https://kurosearch.com', adapter),
      rule34UserId: '1',
      rule34ApiKey: 'test',
    ).autocomplete(search: 'mi');
    expect(tags, hasLength(8));
    expect(adapter.requests.single.queryParameters['name_pattern'], 'mi%');
  });
}
