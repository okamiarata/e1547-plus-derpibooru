import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §742: searching Twitch returned site assets as posts
/// (favicon-32-….png, settings.….js, opensearch.xml,
/// core-….css) because the SPA search page was scraped
/// for links. Search is Helix search/channels with the
/// §741 OAuth session; scraped listings hard-filter
/// asset URLs and foreign hosts in every source.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.body);
  final String body;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? s,
    Future<void>? c,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const StreamingSource twitch = StreamingSource(
    name: 'Twitch',
    kind: StreamingSourceKind.twitch,
    baseUrl: 'https://www.twitch.tv/directory/all',
    secret: 'oauth-token',
    authKind: 'oauth',
  );

  test('§742 scraped Twitch page yields no asset posts', () {
    const String html = '''
<link rel="icon" href="https://assets.twitch.tv/assets/favicon-32-5c61aa63605bca4f740d.png">
<link href="https://assets.twitch.tv/assets/favicon-16-24c010b0dab5e56aef81.png">
<script src="https://assets.twitch.tv/config/settings.6f791157284efb328a6e2a0d4bd52823.js"></script>
<link href="https://www.twitch.tv/opensearch.xml">
<link href="https://assets.twitch.tv/assets/core-df022b9b64cd2816ef91.css">
<a href="https://www.twitch.tv/furrychannel">Furry</a>
<a href="https://evil.example/phish">x</a>
''';
    final entries = parseStreamingDefinedCards(
      html,
      twitch,
      'https://www.twitch.tv/search?term=furry',
    );
    expect(entries.map((e) => e.url), ['https://www.twitch.tv/furrychannel']);
  });

  test('§742 asset filter covers sisters', () {
    for (final String url in const [
      'https://kick.com/assets/app.js',
      'https://www.tiktok.com/favicon.ico',
      'https://www.youtube.com/s/player/base.css',
      'https://picarto.tv/static/logo.png',
    ]) {
      expect(streamingUrlIsSiteAsset(Uri.parse(url)), isTrue, reason: url);
    }
    expect(
      streamingUrlIsSiteAsset(Uri.parse('https://www.twitch.tv/somechannel')),
      isFalse,
    );
  });

  test('§742 Twitch search asks Helix, returns channels', () async {
    final adapter = _Adapter('''
{"data":[
 {"id":"1","broadcaster_login":"furrylive","display_name":"FurryLive",
  "title":"Art stream","game_name":"Art","is_live":true,
  "thumbnail_url":"https://static-cdn.jtvnw.net/preview.jpg"},
 {"id":"2","broadcaster_login":"quietfox","display_name":"QuietFox",
  "title":"","game_name":"","is_live":false,"thumbnail_url":""}
]}''');
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await searchStreamingSource(twitch, 'furry', dio: dio);
    expect(adapter.requests.single.uri.host, 'api.twitch.tv');
    expect(adapter.requests.single.uri.path, '/helix/search/channels');
    expect(adapter.requests.single.uri.queryParameters['query'], 'furry');
    expect(entries, hasLength(2));
    expect(entries.first.url, 'https://www.twitch.tv/furrylive');
    expect(entries.first.isLive, isTrue);
    expect(entries.first.category, 'Art');
    expect(entries.last.isLive, isFalse);
  });

  test('§742 no OAuth session is honest, never assets', () async {
    const StreamingSource webOnly = StreamingSource(
      name: 'Twitch',
      kind: StreamingSourceKind.twitch,
      baseUrl: 'https://www.twitch.tv/directory/all',
      secret: 'session=abc',
      authKind: 'web',
    );
    expect(
      () => searchStreamingSource(webOnly, 'furry'),
      throwsA(isA<StateError>()),
    );
  });

  test('§742 empty Helix answer is an honest error', () async {
    final dio = Dio()..httpClientAdapter = _Adapter('{"data":[]}');
    expect(
      () => searchStreamingSource(twitch, 'zzzz', dio: dio),
      throwsA(isA<StateError>()),
    );
  });
}
