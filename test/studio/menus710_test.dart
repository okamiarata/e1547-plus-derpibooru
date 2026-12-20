import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/app/data/navigation.dart';
import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §710 (Okami 2026-12-18 23:50-23:53 CST): §708
/// menu buttons live in the side menu, not chips
/// above the listing; Anikoto opens with episodes;
/// Streaming session confirm is the bottom bubble
/// with real detection.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.routes);
  final Map<String, String> routes;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? s,
    Future<void>? c,
  ) async {
    requests.add(options);
    final String body = routes.entries
        .firstWhere(
          (e) => options.uri.toString().contains(e.key),
          orElse: () => const MapEntry('', ''),
        )
        .value;
    return ResponseBody.fromString(
      body,
      body.isEmpty ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§710 drawer sections per family, exact labels', () {
    List<String> labels(StreamingMenuFamily family) => [
      for (final section in streamingDrawerSections())
        if (section.family == family) section.item.label,
    ];
    expect(labels(StreamingMenuFamily.live), [
      'Home',
      'Categories',
      'Search',
      'Subscriptions',
      'Following',
      'My Categories',
      'Clips',
      'Profile',
    ]);
    expect(labels(StreamingMenuFamily.series), contains('R34'));
    expect(labels(StreamingMenuFamily.video), [
      'Home',
      'Search',
      'Subscriptions',
      'Following',
      'Favourites',
      'Profile',
      'Playlists',
    ]);
    // Every section is a drawer destination.
    final Set<String?> paths = {
      for (final destination in rootDestintations) destination.path,
    };
    for (final section in streamingDrawerSections()) {
      expect(paths, contains(section.path), reason: section.path);
    }
  });

  test('§710 active source row round-trips without secrets', () {
    const StreamingSource source = StreamingSource(
      id: 7,
      name: 'Anikoto',
      kind: StreamingSourceKind.anikoto,
      baseUrl: 'https://anikototv.bz/home',
      secret: 'never-in-row',
    );
    final String row = streamingActiveSourceRow(source);
    expect(row, isNot(contains('never-in-row')));
    final parsed = streamingActiveSourceParse(row);
    expect(parsed.id, 7);
    expect(parsed.kind, StreamingSourceKind.anikoto);
    expect(streamingMenuFamily(parsed.kind!), StreamingMenuFamily.series);
  });

  test('§710 manga drawer exact order paths', () {
    final List<String?> mangaPaths = [
      for (final destination in rootDestintations)
        if (destination.path?.startsWith('/manga/') ?? false) destination.path,
    ];
    expect(mangaPaths, [
      '/manga/home',
      '/manga/hot',
      '/manga/random',
      '/manga/categories',
      '/manga/search',
      '/manga/favourites',
      // §720: Status next to Following/Favourites.
      '/manga/following',
      '/manga/status',
      '/manga/subscriptions',
      '/manga/bookmarks',
      '/manga/collections',
      '/manga/profile',
      '/manga/timeline',
    ]);
  });

  test('§710 no chips above listing; session bubble below', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, isNot(contains('streamingMenuFor(')));
    expect(widget, contains('no section chips above the listing'));
    expect(widget, contains('confirm bubble at the bottom'));
    expect(widget, contains('customHostCaptureSessionReady'));
    expect(widget, contains('Timer.periodic'));
  });

  test('§710 HentaiLa covers Referer; Stripchat popup blocked', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://cdn.hentaila.com/covers/1182.jpg',
    );
    expect(headers?['Referer'], 'https://hentaila.com/');
    expect(headers?['User-Agent'], isNotNull);
    const String page = 'https://hentaila.com/media/x/1';
    expect(
      embeddedNavigationAllowed(
        pageUrl: page,
        requestUrl: 'https://stripchat.com/abc',
        isMainFrame: true,
      ),
      isFalse,
    );
    expect(
      embeddedNavigationAllowed(
        pageUrl: page,
        requestUrl: 'https://cdn.tsyndicate.com/sdk.js',
        isMainFrame: false,
      ),
      isFalse,
    );
    expect(
      embeddedNavigationAllowed(
        pageUrl: page,
        requestUrl: 'https://www.yourupload.com/embed/1',
        isMainFrame: false,
      ),
      isTrue,
    );
    expect(
      embeddedNavigationAllowed(
        pageUrl: page,
        requestUrl: 'https://hentaila.com/media/x/2',
        isMainFrame: true,
      ),
      isTrue,
    );
    final String js = episodePlayerIsolationJs(page)!;
    expect(js, contains('window.open'));
    expect(js, contains('stripchat.com'));
    expect(js, isNot(contains('appendChild')));
  });

  test('§710 Hentai Haven session validates via user-status', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('hentaiHavenSessionAuthenticated'));
    expect(widget, contains('https://cms.hentaihaven.xxx/'));
    final String data = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(data, contains('cms.hentaihaven.xxx/api/v1/user-status'));
    expect(data, contains("inner['isAuthenticated'] == true"));
  });

  test('§710 Anikoto ajax first, other anime links ignored', () async {
    const StreamingSource anikoto = StreamingSource(
      name: 'Anikoto',
      kind: StreamingSourceKind.anikoto,
      baseUrl: 'https://anikototv.bz/home',
    );
    // Watch page links another anime's episode (recent
    // sidebar) and carries the id in a script, not the
    // §700 watch-wrap shape.
    const watch =
        '<a href="/watch/other-anime-zz/ep-9" title="Other">x</a>'
        '<script>const animeId = "1544"; var vrf = "tok123";</script>';
    final String list = jsonEncode({
      'status': 200,
      'result':
          '<ul><li data-html="true"><a data-dub="0" data-num="1" '
          'data-sub="1" href="#" title="First">1</a></li>'
          '<li title="Second"><a href="/watch/beastars-zyxna/ep-2">2</a></li>'
          '</ul>',
    });
    final adapter = _Adapter({
      '/watch/beastars-zyxna': watch,
      '/ajax/episode/list/1544': list,
    });
    final entries = await browseStreamingSource(
      anikoto,
      path: 'https://anikototv.bz/watch/beastars-zyxna',
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(entries.map((e) => e.url), [
      'https://anikototv.bz/watch/beastars-zyxna/ep-1',
      'https://anikototv.bz/watch/beastars-zyxna/ep-2',
    ]);
    expect(entries.first.title, 'Episode 1 — First');
    expect(entries.last.title, 'Episode 2 — Second');
    expect(
      adapter.requests.map((r) => r.uri.toString()),
      contains(contains('vrf=tok123')),
    );
    expect(anikotoAnimeIdFromWatchHtml(watch), '1544');
    expect(anikotoVrfFromWatchHtml(watch), 'tok123');
  });
}
