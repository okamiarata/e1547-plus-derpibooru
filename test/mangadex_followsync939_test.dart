import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

/// §939: FollowSync on MangaDex died with
/// `type 'String' is not a subtype of type 'List<dynamic>'`
/// in TagClient.aliases: MangaDex has no /tag_aliases.json,
/// so the HTML app shell (a String) hit the List cast.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.contentType = 'text/html'});

  final Object body;
  final String contentType;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      body is String ? body as String : jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

TagClient _client(String baseUrl, _FakeAdapter adapter) {
  final Dio dio = Dio(BaseOptions(baseUrl: baseUrl));
  dio.httpClientAdapter = adapter;
  return TagClient(dio: dio);
}

void main() {
  test('§939 MangaDex aliases answer null without a request', () async {
    final _FakeAdapter adapter = _FakeAdapter('<html>shell</html>');
    final TagClient client = _client('https://mangadex.org', adapter);

    expect(
      await client.aliases(query: {'search[antecedent_name]': 'x'}),
      isNull,
    );
    expect(adapter.requests, isEmpty);
  });

  test('§939 HTML shell shape means no alias, never a cast crash', () async {
    final _FakeAdapter adapter = _FakeAdapter('<html>shell</html>');
    final TagClient client = _client('https://example.org', adapter);

    expect(
      await client.aliases(query: {'search[antecedent_name]': 'x'}),
      isNull,
    );
  });

  test('§939 mixed list shapes keep the first live consequent', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      'junk',
      {'status': 'deleted', 'consequent_name': 'gone'},
      {'status': 'active', 'consequent_name': 42},
      {'status': 'active', 'consequent_name': 'kept'},
    ], contentType: 'application/json');
    final TagClient client = _client('https://example.org', adapter);

    expect(
      await client.aliases(query: {'search[antecedent_name]': 'x'}),
      'kept',
    );
  });
}
