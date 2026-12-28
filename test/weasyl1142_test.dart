import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/danbooru.dart';
import 'package:e1547/shared/data/weasyl.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1142 (Okami 2026-12-28 11:44 CST): PC Gallery Weasyl
/// Anonymous «Failed to load posts». A rejected API key on
/// a public GET retries guest; API legs carry the guest
/// marker so the website cookie stays home; a String JSON
/// body still parses.
class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final bool hasKey = options.headers.containsKey('X-Weasyl-API-Key');
    if (options.uri.path.contains('whoami')) {
      return ResponseBody.fromString('{}', hasKey ? 401 : 200);
    }
    if (hasKey) return ResponseBody.fromString('{}', 401);
    return ResponseBody.fromString(
      jsonEncode([
        {'submitid': 1, 'title': 'hola'},
      ]),
      200,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§1142 rejected key retries public frontpage as guest', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final Object? data = await weasylApi(
      dio,
      '/api/submissions/frontpage',
      apiKey: 'stale-key',
    );
    expect(data, isList);
    expect(adapter.requests, hasLength(2));
    expect(
      adapter.requests.last.headers.containsKey('X-Weasyl-API-Key'),
      isFalse,
    );
    expect(
      adapter.requests.every(
        (r) => r.extra[danbooruGuestRetryExtra] == true,
      ),
      isTrue,
    );
  });

  test('§1142 whoami never retries guest', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await expectLater(
      weasylApi(dio, '/api/whoami', apiKey: 'bad-key'),
      throwsA(isA<WeasylException>()),
    );
    expect(adapter.requests, hasLength(1));
  });
}
