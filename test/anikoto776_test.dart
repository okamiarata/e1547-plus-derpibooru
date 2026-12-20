import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §776 (Okami 2026-12-20 00:45–00:46 CST): Anikoto
/// Home and Hot looked identical, opening a series
/// died «without episodes», titles carried &#039;,
/// and Random showed the Hot/Home grid.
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

String _page(String mainTitle, String slug) =>
    // Same spotlight carousel on every listing page.
    '<div class="ak-btns"><a href="/watch/spotlight-abc12">'
    '<img src="https://cdn.example/s.jpg" alt="Spotlight"></a></div>'
    '<a class="item lead rank1" href="/watch/ranked-def34">Ranked</a>'
    '<div class="ani items"><div class="item">'
    '<div class="ani poster tip" data-tip="9041">'
    '<a href="/watch/$slug/ep-12">'
    '<img src="https://cdn.example/m.jpg" alt="$mainTitle"></a></div>'
    '<div class="info"><a class="name d-title" '
    'href="/watch/$slug/ep-12">$mainTitle</a></div></div></div>';

void main() {
  const StreamingSource anikoto = StreamingSource(
    name: 'Anikoto',
    kind: StreamingSourceKind.anikoto,
    baseUrl: 'https://anikoto.cz/latest-updated',
  );

  test('§776 Home/Hot parse their own listing, not spotlight', () async {
    final adapter = _Adapter({
      '/latest-updated': _page('Kusunoki&#039;s Garden', 'kusunoki-aaa11'),
      '/most-viewed': _page('Dr. Stone', 'dr-stone-bbb22'),
    });
    final home = await browseStreamingDefinedSection(
      anikoto,
      StreamingBrowseMode.newStreams,
      dio: Dio()..httpClientAdapter = adapter,
    );
    final hot = await browseStreamingDefinedSection(
      anikoto,
      StreamingBrowseMode.popular,
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(home.map((e) => e.title), ["Kusunoki's Garden"]);
    expect(hot.map((e) => e.title), ['Dr. Stone']);
    // Main cards link the latest episode; the card is
    // the series folder that opens its episode list.
    expect(home.single.url, 'https://anikoto.cz/watch/kusunoki-aaa11');
    expect(home.single.isFolder, isTrue);
    expect(home.single.originId, '9041');
    expect(
      adapter.requests.map((r) => r.uri.path),
      containsAll(['/latest-updated', '/most-viewed']),
    );
  });

  test('§776 opening a series loads episodes via ajax', () async {
    final adapter = _Adapter({
      '/watch/dr-stone-bbb22':
          '<div class="page-watchtv watch-wrap" data-id="777" '
          'data-url="https://anikoto.cz/watch/dr-stone-bbb22"></div>',
      '/ajax/episode/list/777': jsonEncode({
        'status': 200,
        'result':
            '<ul><li title="The Academy&#39;s Top Dogs">'
            '<a href="#" data-num="1" data-sub="1" data-dub="0">'
            '<b>1</b></a></li></ul>',
      }),
    });
    final entries = await browseStreamingSource(
      anikoto,
      path: 'https://anikoto.cz/watch/dr-stone-bbb22',
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(entries.single.title, "Episode 1 — The Academy's Top Dogs");
    expect(entries.single.url, endsWith('/watch/dr-stone-bbb22/ep-1'));
    final ajax = adapter.requests.firstWhere(
      (r) => r.uri.path.contains('/ajax/episode/list/'),
    );
    expect(ajax.headers['X-Requested-With'], 'XMLHttpRequest');
    expect(ajax.headers['Referer'], 'https://anikoto.cz/watch/dr-stone-bbb22');
    expect(ajax.headers['User-Agent'], contains('Chrome/'));
  });

  test('§776 Random is one anime, never the grid', () async {
    final watchAdapter = _Adapter({
      '/random':
          '<meta property="og:title" content="Beastars">'
              '<meta property="og:image" content="https://cdn.example/b.jpg">'
              '<div class="watch-wrap" data-id="1544" '
              'data-url="https://anikoto.cz/watch/beastars-zyxna"></div>' +
          _page('Other', 'other-ccc33'),
    });
    final random = await browseStreamingDefinedSection(
      anikoto,
      StreamingBrowseMode.random,
      dio: Dio()..httpClientAdapter = watchAdapter,
    );
    expect(random, hasLength(1));
    expect(random.single.title, 'Beastars');
    expect(random.single.url, 'https://anikoto.cz/watch/beastars-zyxna');
    expect(random.single.isFolder, isTrue);

    final listingAdapter = _Adapter({
      '/random': _page('Only One', 'only-ddd44'),
    });
    final drawn = await browseStreamingDefinedSection(
      anikoto,
      StreamingBrowseMode.random,
      dio: Dio()..httpClientAdapter = listingAdapter,
    );
    expect(drawn, hasLength(1));
    expect(drawn.single.title, 'Only One');
  });

  test('§776 entities decode numeric, hex and named', () {
    expect(
      anikotoDecodeEntities(
        'Kusunoki&#039;s &quot;Garden&quot; &#x27;ok&#x27;',
      ),
      'Kusunoki\'s "Garden" \'ok\'',
    );
  });

  test('§776 genre folders use site slugs and filter', () async {
    final cats = streamingDefinedCategories(anikoto, nsfwAllowed: true);
    expect(
      cats.firstWhere((e) => e.title == 'Action & Adventure').url,
      'https://anikoto.cz/genre/action-adventure',
    );
    expect(
      cats.firstWhere((e) => e.title == 'Sci-Fi & Fantasy').url,
      'https://anikoto.cz/genre/sci-fi-fantasy',
    );
    final adapter = _Adapter({
      '/genre/action': _page('Action Title', 'action-eee55'),
    });
    final entries = await browseStreamingSource(
      anikoto,
      path: 'https://anikoto.cz/genre/action',
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(entries.map((e) => e.title), ['Action Title']);
  });

  test('§776 search cards are series folders, no fake count', () async {
    final adapter = _Adapter({'/search': _page('Beastars', 'beastars-zyxna')});
    final entries = await searchStreamingSource(
      anikoto,
      'Beastars',
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(entries.single.isFolder, isTrue);
    expect(entries.single.url, 'https://anikoto.cz/watch/beastars-zyxna');
    expect(entries.single.category, isNot(contains('episode')));
    final folders = streamingSeriesFolders(
      entries,
      kind: StreamingSourceKind.anikoto,
      internalPathFor: (key) => 'fluffy-series://open?key=$key',
    );
    expect(folders.single.category, isNot(contains('1 episode')));
  });

  test('§776 Weekly reads schedule ajax cards guest', () async {
    final adapter = _Adapter({
      '/ajax/schedule/page': jsonEncode({
        'status': 200,
        'result':
            '<a class="sc-card" '
            'href="https://anikoto.cz/watch/beastars-zyxna/ep-1?type=sub" '
            'data-type="sub" data-tip="1544">'
            '<img src="https://cdn.example/b.jpg" alt="">'
            '<span class="sc-tt"><div class="sc-name d-title">'
            'Beastars</div><div class="sc-meta">'
            '<span class="sc-tg sub">SUB</span>'
            '<span class="sc-ep">Episode 1</span></div></span></a>',
      }),
    });
    final entries = await browseStreamingDefinedSection(
      anikoto,
      StreamingBrowseMode.weekly,
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(entries.single.title, 'Beastars');
    expect(entries.single.category, 'Episode 1 · SUB');
    expect(entries.single.url, 'https://anikoto.cz/watch/beastars-zyxna');
    expect(entries.single.isFolder, isTrue);
    expect(adapter.requests.single.uri.path, '/ajax/schedule/page');
  });

  test('§776 session proof uses HAR panel shape', () async {
    final adapter = _Adapter({
      '/auth/ajax/user/panel': jsonEncode({
        'status': 200,
        'result': {
          'html':
              '<a href="https://anikoto.cz/member/continue-watching">'
              'Continue Watching</a>'
              '<a href="https://anikoto.cz/auth/logout">Logout</a>',
        },
      }),
    });
    final ok = await anikotoSessionAuthenticated(const {
      'session': 'fake',
    }, dio: Dio()..httpClientAdapter = adapter);
    expect(ok, isTrue);
    final req = adapter.requests.single;
    expect(req.headers['X-Requested-With'], 'XMLHttpRequest');
    expect(req.headers['Referer'], 'https://anikoto.cz/');
    expect(req.headers['User-Agent'], contains('Chrome/'));
    // Guest panel (login only) never lights (§728).
    final guest = _Adapter({
      '/auth/ajax/user/panel': jsonEncode({
        'status': 200,
        'result': {'html': '<a href="/login">Login</a>'},
      }),
    });
    expect(
      await anikotoSessionAuthenticated(const {
        'session': 'guest',
      }, dio: Dio()..httpClientAdapter = guest),
      isFalse,
    );
  });
}
