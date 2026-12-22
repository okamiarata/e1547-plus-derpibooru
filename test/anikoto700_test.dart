import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/session_error.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/picarto_feed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §700 (Okami 2026-12-18 19:48–19:52 CST): YouTube has
/// no username (Google account via OAuth/web); Anikoto
/// sign-in is its website session and the account
/// library syncs; anime cards carry buttons; selecting
/// an anime loads episodes from the ajax list (HAR),
/// not from the watch HTML.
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
  const StreamingSource anikoto = StreamingSource(
    name: 'Anikoto',
    kind: StreamingSourceKind.anikoto,
    baseUrl: 'https://anikototv.bz/home',
  );
  const StreamingSource anikotoWeb = StreamingSource(
    name: 'Anikoto',
    kind: StreamingSourceKind.anikoto,
    baseUrl: 'https://anikototv.bz/home',
    secret: 'session=fake',
    authKind: 'web',
  );

  test('§700 username only where a username exists', () {
    expect(streamingKindUsesUsername(StreamingSourceKind.youtube), isFalse);
    expect(streamingKindUsesUsername(StreamingSourceKind.anikoto), isFalse);
    expect(streamingKindUsesUsername(StreamingSourceKind.kick), isFalse);
    expect(streamingKindUsesUsername(StreamingSourceKind.picarto), isFalse);
    expect(streamingKindUsesUsername(StreamingSourceKind.nextcloud), isTrue);
    expect(streamingKindUsesUsername(StreamingSourceKind.jellyfin), isTrue);
    expect(streamingKindUsesUsername(StreamingSourceKind.anivexa), isTrue);
    expect(streamingKindUsesUsername(StreamingSourceKind.twitch), isTrue);
    final widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('streamingKindUsesUsername(_preset.kind)'));
    expect(widget, contains('streamingKindUsesUsername(source.kind)'));
    expect(widget, contains('Google account (email)'));
  });

  test('§700 Anikoto episodes from ajax list (HAR shape)', () async {
    const watch =
        '<div class="page-watchtv watch-wrap" data-id="1544" '
        'data-url="https://anikototv.bz/watch/beastars-zyxna"></div>'
        '<meta property="og:image" content="https://cdn.example/b.jpg">';
    final String list = jsonEncode({
      'status': 200,
      'result':
          '<ul><li title="The Moon and the Beast" data-html="true">'
          '<a href="#" data-id="28499" data-num="1" data-sub="1" '
          'data-dub="1"><b>1</b></a></li>'
          '<li title="Second" data-html="true">'
          '<a href="#" data-id="28500" data-num="2" data-sub="1" '
          'data-dub="0"><b>2</b></a></li></ul>',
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
    expect(entries, hasLength(2));
    expect(entries.first.url, 'https://anikoto.cz/watch/beastars-zyxna/ep-1');
    expect(entries.first.title, 'Episode 1 — The Moon and the Beast');
    expect(entries.first.category, 'SUB / DUB');
    expect(entries.last.category, 'SUB');
    expect(entries.first.thumbnailUrl, 'https://cdn.example/b.jpg');
    expect(
      adapter.requests.map((r) => r.uri.path),
      contains('/ajax/episode/list/1544'),
    );
    expect(anikotoAnimeIdFromWatchHtml(watch), '1544');
  });

  test('§700 Anikoto library syncs with web session only', () async {
    expect(
      streamingModesFor(anikoto),
      isNot(contains(StreamingBrowseMode.library)),
    );
    expect(
      streamingModesFor(anikotoWeb),
      contains(StreamingBrowseMode.library),
    );
    expect(anikotoHasWebSession(anikotoWeb), isTrue);
    expect(anikotoAuthHeaders(anikoto), isEmpty);
    final adapter = _Adapter({
      '/member/watch-list':
          '<a href="/watch/frieren-xy9z" title="Frieren">'
          '<img src="https://cdn.example/fr.jpg"></a>',
      '/member/continue-watching':
          '<a href="/watch/beastars-zyxna/ep-3" title="Beastars">'
          '<img src="https://cdn.example/b.jpg"></a>',
    });
    final entries = await browseStreamingSource(
      anikotoWeb,
      path: 'library',
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(entries.map((e) => e.title), contains('Frieren'));
    expect(entries.map((e) => e.url), contains(contains('/ep-3')));
    for (final r in adapter.requests) {
      expect(r.headers['Cookie'], 'session=fake');
      expect(r.headers.containsKey('Authorization'), isFalse);
    }
    // Guest library is an honest sign-in error.
    expect(
      () => browseStreamingSource(
        anikoto,
        path: 'library',
        dio: Dio()..httpClientAdapter = _Adapter(const {}),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('§700 Anikoto session validates against user panel', () async {
    final ok = _Adapter({
      '/auth/ajax/user/panel': jsonEncode({
        'status': 200,
        'result': {
          'html':
              '<a href="https://anikototv.bz/member/watch-list">'
              'Watch List</a><a href="https://anikototv.bz/auth/logout">'
              'Logout</a>',
        },
      }),
    });
    await anikotoValidateWebSession(
      anikotoWeb,
      dio: Dio()..httpClientAdapter = ok,
    );
    expect(ok.requests.single.headers['Cookie'], 'session=fake');
    final bad = _Adapter({
      '/auth/ajax/user/panel': jsonEncode({
        'status': 200,
        'result': {'html': '<a href="/login">Login</a>'},
      }),
    });
    expect(
      () => anikotoValidateWebSession(
        anikotoWeb,
        dio: Dio()..httpClientAdapter = bad,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('§700 anime folder cards carry buttons', () {
    final widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('StreamingSourceKind.anikoto ||'));
    expect(widget, contains('an anime series folder bookmarks'));
    // Card origin id from data-tip (HAR card shape).
    final entries = parseAnikotoCards(
      '<div class="ani poster tip" data-tip="9040">'
      '<a href="/watch/dragon-ball-super-beerus-353c1">'
      '<img src="https://cdn.example/d.jpg" alt="Dragon Ball"></a></div>',
      anikoto,
    );
    expect(entries.single.isFolder, isTrue);
    expect(entries.single.originId, '9040');
  });

  test('§700 Picarto live thumbnail refetches real preview', () {
    final DateTime now = DateTime.fromMillisecondsSinceEpoch(300000 * 42);
    expect(
      picartoLiveThumbnailUrl(
        'https://thumb-eu-west1.picarto.tv/thumbnail/chan_720.jpg',
        now: now,
      ),
      'https://thumb-eu-west1.picarto.tv/thumbnail/chan_720.jpg?t=42',
    );
    // Avatar/other hosts untouched.
    expect(
      picartoLiveThumbnailUrl('https://images.picarto.tv/ptvimages/a.jpg'),
      'https://images.picarto.tv/ptvimages/a.jpg',
    );
    const StreamingSource picarto = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv/explore/stream',
    );
    final entries = parsePicartoOnline([
      {
        'name': 'chan',
        'title': 'Live',
        'thumbnails': {
          'web_large':
              'https://thumb-us-newyork.picarto.tv/thumbnail/chan_720.jpg',
        },
        'avatar': 'https://images.picarto.tv/ptvimages/a.jpg',
      },
    ], picarto);
    expect(entries.single.thumbnailUrl, contains('/thumbnail/chan_720.jpg?t=')); // only web_large in fixture
    final feed = parsePicartoFeed([
      {
        'name': 'chan',
        'thumbnails': {
          'web': 'https://thumb-us-newyork.picarto.tv/thumbnail/chan.jpg',
        },
      },
    ]);
    expect(feed.items.single.imageUrl, contains('/thumbnail/chan.jpg?t='));
  });

  test('§700 streaming fetches time out with honest error', () {
    final dio = streamingDio();
    expect(dio.options.connectTimeout, const Duration(seconds: 15));
    expect(dio.options.receiveTimeout, const Duration(seconds: 25));
    expect(
      friendlySourceError(
        'DioException [connection timeout]: The request '
        'connection took longer than 0:00:15',
      ),
      contains('took too long'),
    );
    expect(
      friendlySourceError('DioException [connection error]'),
      contains('could not be reached'),
    );
  });

  test('§700 AnimeOnsen real catalogue and episodes', () {
    const StreamingSource onsen = StreamingSource(
      name: 'AnimeOnsen',
      kind: StreamingSourceKind.animeonsen,
      baseUrl: 'https://www.animeonsen.xyz',
    );
    final index = parseAnimeOnsenIndex({
      'content': [
        {
          'content_id': 'jXbGqb07Ne3OVlHV',
          'content_title': 'Beastars',
          'content_title_en': 'Beastars',
          'total_episodes': 12,
        },
      ],
    }, onsen);
    expect(index.single.isFolder, isTrue);
    expect(index.single.url, contains('/details/jXbGqb07Ne3OVlHV'));
    expect(index.single.thumbnailUrl, contains('/v4/image/210x300/'));
    expect(index.single.category, '12 episodes');
    final search = parseAnimeOnsenIndex({
      'hits': [
        {'content_id': 'abc', 'content_title': 'Beastars 2nd Season'},
      ],
    }, onsen);
    expect(search.single.title, 'Beastars 2nd Season');
    final episodes = parseAnimeOnsenEpisodes(
      {
        'metadata': {
          'content_title_en': 'Beastars Season 2',
          'total_episodes': 2,
          'episode': [
            1,
            {},
            {
              '1': {'contentTitle_episode_en': 'Alarm'},
              '2': {'contentTitle_episode_en': 'Grey Police Hound'},
            },
          ],
        },
      },
      onsen,
      'dG2Xe9OTcTkK2HYS',
    );
    expect(episodes, hasLength(2));
    expect(episodes[1].title, contains('Episode 2 — Grey Police Hound'));
    expect(episodes[1].url, contains('/watch/dG2Xe9OTcTkK2HYS?episode=2'));
  });

  test('§700 Hentai Haven 403 asks website session', () {
    expect(
      sessionErrorNeedsSignIn(
        'Hentai Haven answered 403. Sign in with a '
        'website session inside FluffyHoofs',
      ),
      isTrue,
    );
  });

  test('§700 AniPM posters and episode stills', () {
    const StreamingSource anipm = StreamingSource(
      name: 'AniPM',
      kind: StreamingSourceKind.anipm,
      baseUrl: 'https://anipm.pk',
    );
    final items = parseAniPmItems({
      'items': [
        {
          'id': 1544,
          'title': 'Beastars',
          'poster': '/api/anime/cover?key=abc',
          'routeId': 'beastars-1544-oqiqjl',
          'subCount': 12,
          'dubCount': 12,
        },
      ],
    }, anipm);
    expect(items.single.isFolder, isTrue);
    expect(
      items.single.thumbnailUrl,
      'https://anipm.pk/api/anime/cover?key=abc',
    );
    expect(items.single.category, 'SUB / DUB');
    final episodes = parseAniPmEpisodes(
      {
        'id': 1544,
        'title': 'Beastars',
        'poster': '/api/anime/cover?key=abc',
        'episodes': [
          {
            'number': 1,
            'title': 'The Moon and the Beast',
            'thumbnail': '/api/anime/art/still/107660/1',
            'sub': true,
            'dub': true,
          },
        ],
      },
      anipm,
      'beastars-1544-oqiqjl',
    );
    expect(episodes.single.thumbnailUrl, contains('/art/still/107660/1'));
    expect(episodes.single.url, contains('?ep=1'));
  });

  test('§700 episode page isolates only the player', () {
    // §882: AniPM keeps its page (no isolation hiding
    // the site play surface); §893 route is ?ep=<n>.
    expect(
      episodePlayerIsolationJs('https://anipm.pk/anime/x?ep=1'),
      contains('__fluffyAniPm'),
    );
    expect(
      episodePlayerIsolationJs('https://player.twitch.tv/?channel=x'),
      isNull,
    );
  });

  test('§700 Jellyfin username login, no repeated domain', () {
    expect(jellyfinUsernameIsId('okamiarata'), isFalse);
    expect(jellyfinUsernameIsId('0123456789abcdef0123456789abcdef'), isTrue);
    expect(
      normalizeOwnServerUrl(
        StreamingSourceKind.jellyfin,
        'https://jelly.example.com/jelly.example.com/web',
      ),
      'https://jelly.example.com',
    );
    expect(
      normalizeOwnServerUrl(
        StreamingSourceKind.jellyfin,
        'jelly.example.com/web',
      ),
      'https://jelly.example.com',
    );
  });
}
