import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

StreamingSource _src() => StreamingSource(
  name: 'AnimeOnsen',
  kind: StreamingSourceKind.animeonsen,
  baseUrl: 'https://www.animeonsen.xyz',
  secret: 'session=abc',
);

class _Fake implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({'content': []}),
    401,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() {
    websitePageScriptRunner = null;
    websiteJsonFetcher = null;
    websiteJsonPoster = null;
  });

  test('§982 hidden page script carries live-token scan', () async {
    String? seenScript;
    websitePageScriptRunner = ({required pageUrl, required script}) async {
      seenScript = script;
      return jsonEncode({
        'status': 200,
        'hasToken': true,
        'body': jsonEncode({
          'content': [
            {
              'content_id': 'abc',
              'content_title_en': 'Show',
              'total_episodes': 3,
            },
          ],
        }),
      });
    };
    final entries = await fetchAnimeOnsenHome(
      _src(),
      dio: Dio()..httpClientAdapter = _Fake(),
    );
    expect(entries.first.title, 'Show');
    expect(seenScript, contains('localStorage'));
    expect(seenScript, contains('Authorization'));
    expect(seenScript, contains('hasToken'));
  });

  test('§982 saved secret prefers JWT over profile id', () {
    const jwt = 'aaa111.bbb222.ccc333';
    final secret = animeOnsenWebSessionSecret('session=abc', {
      'user_id': '12345678901234567890',
      'persist:auth': jsonEncode({'token': jwt}),
    });
    expect(secret, contains('__fluffy_bearer=$jwt'));
  });
}
