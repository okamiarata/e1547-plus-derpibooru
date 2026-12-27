import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake transport: answers the HAR shapes by path,
/// no network, no real session values.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ({int status, Object? body}) Function(RequestOptions options) handler;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    final result = handler(options);
    return ResponseBody.fromString(
      jsonEncode(result.body),
      result.status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _row(String hash, String title) => {
  'k': hash,
  's': 'obra-$hash',
  't': title,
  'a': 'Artista Uno',
  'n': 2,
  'c': 'https://m.hanimu.tv/tok/$hash/cover.avif',
};

Map<String, dynamic> _detail(
  String hash,
  String title, {
  List<String> tags = const ['full color'],
}) => {
  'k': hash,
  's': 'obra-$hash',
  't': title,
  'a': 'Artista Uno',
  'n': 2,
  'c': 'https://m.hanimu.tv/tok/$hash/cover.avif',
  'al': ['Alias $title'],
  'd': 'Sinopsis de $title.',
  'artists': ['Artista Uno'],
  'parodies': ['Serie Original'],
  'tags': tags,
  'y': 2024,
  'pd': '2024-05-01',
  'pages': [
    'https://m.hanimu.tv/tok/$hash/0001.avif',
    'https://m.hanimu.tv/tok/$hash/0002.avif',
  ],
  'more': [_row('more$hash', 'Otra obra')],
};

void main() {
  test('§1097 preset Manga-only, NSFW, guest+web session, no heart', () {
    const String host = 'https://hanimu.tv';
    expect(sourcePresetForHost(host)?.name, 'Hanimu');
    expect(isHanimuHost(host), isTrue);
    expect(isHanimuHost('https://www.hanimu.tv'), isTrue);
    expect(isHanimuHost('https://hanime.tv'), isFalse);
    expect(isMangaSeriesSource(host), isTrue);
    expect(isCommunityGallerySource(host), isFalse);
    expect(isDualGalleryMangaSource(host), isFalse);
    expect(isNsfwClassifiedSourceHost(host), isTrue);
    expect(sourceGuestAllowed(host), isTrue);
    expect(sourceGuestOnly(host), isFalse);
    expect(sourceWebsiteSessionOnly(host), isTrue);
    expect(sourceOffersApiKeyField(host), isFalse);
    expect(isKnownNonBooruHost(host), isTrue);
    expect(isAdultMangaArchiveHost(host), isTrue);
    // Manga has no account favourite: no heart, no
    // Favourites/Profile section, Bookmarks instead.
    expect(supportsPostFavorite(host), isFalse);
    expect(sourceHasFavouritesSection(host), isFalse);
    expect(sourceHasProfileSection(host), isFalse);
    // Session cookie scope: apex/www only, never CDN.
    expect(hanimuSessionCookieAllowed('hanimu.tv'), isTrue);
    expect(hanimuSessionCookieAllowed('www.hanimu.tv'), isTrue);
    expect(hanimuSessionCookieAllowed('m.hanimu.tv'), isFalse);
    expect(hanimuBaseUrl, 'https://hanimu.tv');
  });

  test('§1097 list parser: cards partial, no tags, canonical source', () {
    final List<Post> posts = parseHanimuMangaList({
      'total': 2,
      'rows': [_row('listaaaa01', 'Obra Lista'), _row('listbbbb02', 'Otra')],
    });
    expect(posts, hasLength(2));
    final Post card = posts.first;
    expect(card.allTags, isEmpty);
    expect(isHanimuPartialPost(card), isTrue);
    expect(card.rating, Rating.e);
    expect(card.uploaderName, 'Artista Uno');
    expect(card.sources, ['https://hanimu.tv/manga/obra-listaaaa01']);
    expect(card.pools, [card.id]);
    expect(card.preview, contains('m.hanimu.tv'));
    expect(hanimuKeyForId(card.id), 'manga:listaaaa01');
    expect(hanimuHashForId(card.id), 'listaaaa01');
    expect(hanimuIsPageId(card.id), isFalse);
  });

  test('§1097 detail parser: pages, tag buckets, work id != page id', () {
    final detail = parseHanimuMangaDetail(
      _detail('detaaaaa03', 'Obra Detalle'),
    );
    expect(detail.pages, hasLength(2));
    expect(detail.post.allTags, contains('full_color'));
    expect(detail.post.tags['artist'], ['artista_uno']);
    expect(detail.post.tags['copyright'], ['serie_original']);
    expect(detail.post.description, startsWith('Obra Detalle\nSinopsis'));
    expect(detail.post.sources, ['https://hanimu.tv/manga/obra-detaaaaa03']);
    expect(detail.post.pools, [detail.post.id]);
    expect(detail.post.relationships.children, [
      for (final Post p in detail.pages) p.id,
    ]);
    expect(isHanimuPartialPost(detail.post), isFalse);
    final Post page = detail.pages.first;
    expect(page.id, isNot(detail.post.id));
    expect(page.relationships.parentId, detail.post.id);
    expect(page.file, endsWith('/0001.avif'));
    expect(page.ext, 'avif');
    expect(isHanimuPartialPost(page), isFalse);
    expect(hanimuIsPageId(page.id), isTrue);
    expect(hanimuHashForId(page.id), 'detaaaaa03');
    expect(hanimuId('manga:detaaaaa03'), detail.post.id);
    expect(hanimuId('page:detaaaaa03:1'), page.id);
  });

  test('§1097 categories: real tags, prohibited never listed', () {
    final categories = parseHanimuCategories({
      'tags': [
        {'name': 'schoolgirl outfit', 'n': 900},
        {'name': 'petite', 'n': 50},
        {'name': 'full color', 'n': 500},
        {'name': 'kogal', 'n': 10},
        {'name': 'loli', 'n': 999},
      ],
    });
    expect(categories.map((c) => c.name), ['full color', 'petite', 'kogal']);
    expect(categories.first.query, 'tag:full_color');
  });

  test('§1097 query translation + prohibited search is empty', () async {
    expect(hanimuSearchQuery('', 1), {'sort': 'new', 'n': 48, 'o': 0});
    expect(hanimuSearchQuery('order:score', 2), {
      'sort': 'popular',
      'n': 48,
      'o': 48,
    });
    expect(hanimuSearchQuery('tag:full_color', 1)?['tag'], 'full color');
    expect(hanimuSearchQuery('wolf_tales', 1)?['q'], 'wolf tales');
    expect(hanimuSearchQuery('artist:artista_uno', 1)?['q'], 'artista uno');
    expect(hanimuSearchQuery('tag:schoolgirl_outfit', 1), isNull);
    expect(hanimuSearchQuery('loli', 1), isNull);
    expect(hanimuQueryProhibited('-loli wolf'), isFalse);

    final _FakeAdapter adapter = _FakeAdapter(
      (_) => (status: 200, body: {'total': 0, 'rows': []}),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Post> posts = await hanimuSearch(dio, tags: 'tag:loli');
    expect(posts, isEmpty);
    expect(adapter.requests, 0);
  });

  test('§1097 enrichment blocks by detail tags, unknown stays', () async {
    final _FakeAdapter adapter = _FakeAdapter((options) {
      final String path = options.uri.path;
      if (path == '/api/manga') {
        return (
          status: 200,
          body: {
            'total': 3,
            'rows': [
              _row('enrichgood', 'Obra Buena'),
              _row('enrichbad0', 'Obra Bloqueada'),
              _row('enrichunk0', 'Obra Desconocida'),
            ],
          },
        );
      }
      if (path == '/api/manga/enrichgood') {
        return (status: 200, body: _detail('enrichgood', 'Obra Buena'));
      }
      if (path == '/api/manga/enrichbad0') {
        return (
          status: 200,
          body: _detail(
            'enrichbad0',
            'Obra Bloqueada',
            tags: ['schoolgirl outfit'],
          ),
        );
      }
      return (status: 500, body: {'error': 'boom'});
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Post> posts = await hanimuSearch(dio);
    expect(posts, hasLength(2));
    final Post good = posts.first;
    expect(good.description, startsWith('Obra Buena'));
    expect(good.allTags, contains('full_color'));
    expect(good.relationships.children, hasLength(2));
    final Post unknown = posts.last;
    expect(unknown.description, 'Obra Desconocida');
    expect(unknown.allTags, isEmpty);
    expect(isHanimuPartialPost(unknown), isTrue);
    expect(hanimuHashProhibited('enrichbad0'), isTrue);
    // The blocked work's detail throws, no unlock.
    await expectLater(
      hanimuDetail(dio, 'enrichbad0'),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('§1097 detail block + adult archive minor signal alone', () async {
    final _FakeAdapter adapter = _FakeAdapter(
      (_) => (
        status: 200,
        body: _detail('detailbad0', 'Obra Mala', tags: ['petite', 'loli']),
      ),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await expectLater(
      hanimuDetail(dio, 'detailbad0'),
      throwsA(isA<UnsupportedError>()),
    );
    expect(
      prohibitedSignals(
        host: hanimuBaseUrl,
        tags: ['schoolgirl_outfit'],
        rating: Rating.s,
      ),
      isTrue,
    );
    expect(
      prohibitedSignals(
        host: hanimuBaseUrl,
        tags: ['petite', 'kogal'],
        rating: Rating.e,
      ),
      isFalse,
    );
  });

  test('§1097 hanimuMeSignedIn guest vs signed-in', () {
    expect(hanimuMeSignedIn({'user': null, 'library': []}), isFalse);
    expect(
      hanimuMeSignedIn({
        'user': {'username': ''},
      }),
      isFalse,
    );
    expect(
      hanimuMeSignedIn({
        'user': {'username': 'okami'},
      }),
      isTrue,
    );
    expect(hanimuMeSignedIn('{"user":{"username":"okami"}}'), isTrue);
    expect(hanimuMeSignedIn('{"user":null}'), isFalse);
    expect(hanimuMeSignedIn(null), isFalse);
  });

  test('§1097 random draws over total and enriches', () async {
    final _FakeAdapter adapter = _FakeAdapter((options) {
      if (options.uri.path == '/api/manga') {
        return (
          status: 200,
          body: {
            'total': 10,
            'rows': [_row('randomgood', 'Obra Azar')],
          },
        );
      }
      return (status: 200, body: _detail('randomgood', 'Obra Azar'));
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final Post post = await hanimuRandom(dio, random: Random(7));
    expect(post.description, startsWith('Obra Azar'));
    expect(post.relationships.children, hasLength(2));
  });
}
