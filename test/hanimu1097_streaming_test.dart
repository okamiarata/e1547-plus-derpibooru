import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1097 Hanimu (hanimu.tv, not Hanime) Streaming
/// face: public catalogue API, official embed only
/// (never `video.hls`), optional web session for the
/// account library, hard block on minor signals in
/// the complete tags. Fixtures inline, no network,
/// no session values.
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
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object? body, [int status = 200]) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

Map<String, Object?> _video({
  String slug = 'wolf-series-1',
  String title = 'Wolf Series Episode 1',
  List<String> tags = const ['wolf', 'romance'],
}) => {
  'slug': slug,
  'title': title,
  'titles': [title],
  'series': {'slug': 'wolf-series', 'name': 'Wolf Series', 'episode': 1},
  'studio': {'slug': 'queen-bee', 'name': 'Queen Bee'},
  'released': '2026-01-01',
  'duration': 1200,
  'tags': tags,
  'description': 'A grown-up wolf romance.',
  'censored': false,
  'views': 10,
  'likes': 2,
  'url': 'https://hanimu.tv/videos/$slug',
  'embed': {'url': 'https://hanimu.tv/embed/$slug', 'html': '<iframe/>'},
  'images': {
    'still': 'https://cdn.example/still.jpg',
    'cover': 'https://cdn.example/cover.jpg',
    'thumb': 'https://cdn.example/thumb.jpg',
  },
  // Present in the payload, never parsed or used:
  // streams only through the official player.
  'video': {'hls': 'https://cdn.example/never.m3u8', 'height': 1080},
};

void main() {
  const hanimu = StreamingSource(
    name: 'Hanimu',
    kind: StreamingSourceKind.hanimu,
    baseUrl: 'https://hanimu.tv',
    nsfw: true,
  );

  test('§1097 catalogue parses to embed entry + series folder', () {
    final HanimuCataloguePage page = parseHanimuCataloguePage({
      'total': 2,
      'limit': 60,
      'offset': 0,
      'next': null,
      'items': [
        _video(),
        _video(slug: 'wolf-series-2', title: 'Wolf Series Episode 2'),
      ],
    });
    expect(page.total, 2);
    expect(page.items, hasLength(2));

    final StreamingEntry episode = hanimuEpisodeEntry(page.items.first);
    expect(
      episode.url,
      'https://hanimu.tv/embed/wolf-series-1?controls=0',
    );
    expect(episode.url, isNot(contains('m3u8')));
    expect(episode.nsfw, isTrue);
    expect(episode.isFolder, isFalse);
    expect(episode.author, 'Queen Bee');
    expect(episode.originId, 'wolf-series-1');
    expect(episode.tags, contains('wolf'));
    expect(episode.description, contains('wolf romance'));
    expect(episode.thumbnailUrl, 'https://cdn.example/thumb.jpg');

    // One series folder for both episodes.
    final List<StreamingEntry> folders = hanimuSeriesFolders(page.items);
    expect(folders, hasLength(1));
    expect(folders.single.isFolder, isTrue);
    expect(folders.single.title, 'Wolf Series');
    expect(folders.single.url, 'fluffy-hanimu://series/wolf-series');
    expect(folders.single.nsfw, isTrue);
    expect(streamingIsCategoryFolderUrl(folders.single.url), isFalse);
    expect(
      streamingIsCategoryFolderUrl('fluffy-hanimu://tag/wolf'),
      isTrue,
    );
  });

  test('§1097 series detail keeps episode order, blocked dropped', () {
    final HanimuSeries? series = parseHanimuSeries({
      'slug': 'wolf-series',
      'name': 'Wolf Series',
      'items': [
        _video(),
        _video(
          slug: 'wolf-series-x',
          title: 'Wolf Series extra',
          tags: const ['loli'],
        ),
        _video(slug: 'wolf-series-2', title: 'Wolf Series Episode 2'),
      ],
    });
    expect(series, isNotNull);
    expect(series!.episodes.map((v) => v.slug), [
      'wolf-series-1',
      'wolf-series-2',
    ]);
  });

  test('§1097 hard block: minor-signal tags never paint', () {
    final HanimuCataloguePage page = parseHanimuCataloguePage({
      'total': 3,
      'items': [
        _video(tags: const ['shota']),
        _video(slug: 'ok-1', tags: const ['school', 'romance']),
        _video(slug: 'ok-2', tags: const ["teens' love"]),
      ],
    });
    // `school` alone stays; `shota` and `teens` block.
    expect(page.items.map((v) => v.slug), ['ok-1']);
    expect(hanimuSearchTermBlocked('loli'), isTrue);
    expect(hanimuSearchTermBlocked('wolf'), isFalse);
    expect(
      parseHanimuTags({
        'items': [
          {'name': 'wolf', 'count': 12},
          {'name': 'lolicon', 'count': 3},
        ],
      }).map((t) => t.name),
      ['wolf'],
    );
  });

  test('§1097 presets: video + streaming, guest + web, NSFW', () {
    final List<StreamingPreset> presets = streamingPresets
        .where((p) => p.kind == StreamingSourceKind.hanimu)
        .toList();
    expect(presets, hasLength(2));
    expect(
      presets.map((p) => p.category).toSet(),
      {MultimediaSourceCategory.video, MultimediaSourceCategory.streaming},
    );
    for (final StreamingPreset preset in presets) {
      expect(preset.name, 'Hanimu');
      expect(preset.group, 'Adult / NSFW');
      expect(preset.defaultUrl, 'https://hanimu.tv');
      expect(preset.nsfw, isTrue);
      expect(preset.authOptions, ['none', 'web']);
    }
    expect(streamingSourceGuestOnly(hanimu), isFalse);
    expect(streamingKindIsHentaiSeries(StreamingSourceKind.hanimu), isTrue);
    expect(streamingKindHasPopularRoute(StreamingSourceKind.hanimu), isTrue);
    expect(
      streamingPlaylistsSyncWithAccount(StreamingSourceKind.hanimu),
      isTrue,
    );
    expect(streamingStatusesFor(StreamingSourceKind.hanimu), isNotEmpty);
    expect(streamingUrlIsNsfwService('https://hanimu.tv/embed/x'), isTrue);
    expect(externalMediaUrlIsNsfw('https://hanimu.tv/embed/x'), isTrue);
    // Hanime stays its own service.
    expect(streamingUrlIsNsfwService('https://hanime.tv'), isTrue);
  });

  test('§1097 menu carries only real sections', () {
    expect(
      streamingMenuFor(hanimu).map((item) => item.label),
      [
        'Home',
        'Hot',
        'Random',
        'Categories',
        'Search',
        'Favourites',
        'Following',
        'Playlist',
        'History',
        'Status',
        'Bookmarks',
        'Profile',
      ],
    );
    // Status is local: no defined account route.
    expect(
      streamingDefinedSectionUrl(hanimu, StreamingBrowseMode.status),
      isNull,
    );
    expect(
      streamingDefinedSectionUrl(hanimu, StreamingBrowseMode.favourites),
      isNotNull,
    );
    expect(
      streamingDrawerSections().any(
        (s) =>
            s.family == StreamingMenuFamily.series &&
            s.item.mode == StreamingBrowseMode.history,
      ),
      isTrue,
    );
  });

  test('§1097 like syncs only signed in; guest keeps Bookmarks', () {
    expect(streamingLikeSyncsWithAccount(hanimu), isFalse);
    const signed = StreamingSource(
      name: 'Hanimu',
      kind: StreamingSourceKind.hanimu,
      baseUrl: 'https://hanimu.tv',
      secret: 'session=fixture',
      authKind: 'web',
      nsfw: true,
    );
    expect(streamingLikeSyncsWithAccount(signed), isTrue);
  });

  test('§1097 /api/me library: liked, follows, playlists', () {
    final HanimuMeLibrary? me = parseHanimuMeLibrary({
      'user': {'username': 'okamiarata'},
      'library': {
        'history': [
          {'slug': 'wolf-series-1', 'position': 42, 'at': '2026-01-01'},
        ],
        'votes': [
          {'slug': 'wolf-series-1', 'vote': 1, 'at': '2026-01-01'},
          {'slug': 'other-1', 'vote': -1, 'at': '2026-01-01'},
          {'slug': 'other-2', 'vote': 0, 'at': '2026-01-01'},
        ],
        'playlists': [
          {
            'id': 'later-1',
            'kind': 'later',
            'name': 'Watch Later',
            'visibility': 'private',
            'items': [
              {'slug': 'wolf-series-2', 'addedAt': '2026-01-01'},
            ],
          },
          {
            'id': 'custom-1',
            'kind': 'custom',
            'name': 'Favs',
            'visibility': 'public',
            'items': <Object?>[],
          },
        ],
        'follows': [
          {'series': 'wolf-series', 'at': '2026-01-01'},
          {'series': 'tag:wolf', 'at': '2026-01-01'},
          {'series': 'studio:Queen Bee', 'at': '2026-01-01'},
        ],
        'saved': ['wolf-series-1'],
      },
    });
    expect(me, isNotNull);
    expect(me!.username, 'okamiarata');
    expect(me.likedSlugs, ['wolf-series-1']);
    expect(me.historySlugs, ['wolf-series-1']);
    expect(me.watchLater?.id, 'later-1');
    expect(me.watchLater?.slugs, ['wolf-series-2']);
    expect(me.playlists, hasLength(2));
    expect(me.follows, ['wolf-series', 'tag:wolf', 'studio:Queen Bee']);
    expect(parseHanimuMeLibrary({'user': null}), isNull);
  });

  test('§1097 search grammar: tag: is a filter, never q', () {
    final parsed = hanimuSearchQueryParse('wolf tag:romance tag:fox');
    expect(parsed.text, 'wolf');
    expect(parsed.tags, ['romance', 'fox']);
    // A clicked multi-word tag stays one tag.
    final clicked = hanimuSearchQueryParse('tag:big wolf');
    expect(clicked.text, '');
    expect(clicked.tags, ['big wolf']);
    final plain = hanimuSearchQueryParse('wolf series');
    expect(plain.text, 'wolf series');
    expect(plain.tags, isEmpty);
  });

  test('§1097 search asks catalogue with tag= AND, q separate', () async {
    final _Fake fake = _Fake(
      (_) => _json({
        'total': 1,
        'items': [_video()],
      }),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<StreamingEntry> found = await searchStreamingSource(
      hanimu,
      'wolf tag:romance tag:fox',
      dio: dio,
    );
    expect(found.single.title, 'Wolf Series');
    final Uri uri = fake.requests.single.uri;
    expect(uri.path, '/api/v1/videos');
    expect(uri.queryParameters['q'], 'wolf');
    expect(uri.queryParametersAll['tag'], ['romance', 'fox']);
    // Public catalogue: no cookie, no account marker.
    expect(fake.requests.single.headers['Cookie'], isNull);
    expect(fake.requests.single.headers['X-Hea'], isNull);
    expect(
      fake.requests.single.headers['User-Agent'],
      'FluffyHoofs (+https://okamiarata.xyz)',
    );
  });

  test('§1097 prohibited search term answers empty, no request', () async {
    final _Fake fake = _Fake((_) => _json({'total': 0, 'items': []}));
    final Dio dio = Dio()..httpClientAdapter = fake;
    expect(await searchStreamingSource(hanimu, 'tag:loli', dio: dio), isEmpty);
    expect(await searchStreamingSource(hanimu, 'shota', dio: dio), isEmpty);
    expect(fake.requests, isEmpty);
  });

  test('§1097 like write confirms 204 with cookie + X-Hea', () async {
    final _Fake fake = _Fake(
      (_) => ResponseBody.fromString('', 204),
    );
    final Dio dio = Dio()..httpClientAdapter = fake;
    await hanimuSetLike(
      cookie: 'session=fixture',
      slug: 'wolf-series-1',
      liked: true,
      dio: dio,
    );
    final RequestOptions request = fake.requests.single;
    expect(request.method, 'PUT');
    expect(request.uri.path, '/api/library/votes/wolf-series-1');
    expect(request.headers['X-Hea'], '1');
    expect(request.headers['Cookie'], 'session=fixture');
    expect(request.data, {'vote': 1});

    // A refusal throws; nothing paints as liked.
    final _Fake refused = _Fake(
      (_) => _json({'error': 'nope'}, 401),
    );
    final Dio dio2 = Dio()..httpClientAdapter = refused;
    await expectLater(
      hanimuSetLike(
        cookie: 'session=fixture',
        slug: 'wolf-series-1',
        liked: true,
        dio: dio2,
      ),
      throwsStateError,
    );
    // Guest never writes.
    await expectLater(
      hanimuSetLike(cookie: '', slug: 'wolf-series-1', liked: true, dio: dio),
      throwsStateError,
    );
  });

  test('§1097 guest Favourites asks sign-in, Profile guest card', () async {
    await expectLater(
      browseStreamingDefinedSection(hanimu, StreamingBrowseMode.favourites),
      throwsStateError,
    );
    final List<StreamingEntry> profile = await browseStreamingDefinedSection(
      hanimu,
      StreamingBrowseMode.profile,
    );
    expect(profile.single.needsSignIn, isTrue);
    final List<StreamingEntry> categories =
        await browseStreamingDefinedSection(
          hanimu,
          StreamingBrowseMode.categories,
        );
    expect(categories.map((e) => e.title), ['Tags', 'Studios']);
    expect(categories.every((e) => e.isFolder && e.nsfw), isTrue);
  });
}
