import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Yerf Historical Archive source tests.
///
/// Fixtures in `test/post/data/fixtures/yerf/`, captured live
/// 2026-12-03:
/// - `front.html`: the front page, trimmed to its first three
///   featured works.
/// - `artist-mincmary.html`: Mary Minch's gallery page 1,
///   trimmed to its first three works (the full page has 30,
///   and links page 2 of 3).
/// - `artists.html`: the artist index, trimmed to its first
///   eight entries (the full index has 590).
///
/// The client tests run against a local HTTP server that serves
/// these fixtures: the client's Dio points at it, while the
/// identity host stays `yerf.metafur.org` (the client branches
/// on the identity host, and fetches relative paths through its
/// Dio — the same split the Twitter tests use with the Nitter
/// instance header).
void main() {
  setUpAll(() async {
    initializeTestApp();
  });

  String loadHtml(String name) =>
      File('test/post/data/fixtures/yerf/$name').readAsStringSync();

  group('artist gallery mapping', () {
    test('maps an artist page with dates and descriptions', () {
      final (:posts, :hasNextPage, totalPages: _) = yerfListPageFromHtml(
        loadHtml('artist-mincmary.html'),
        baseUrl: yerfBaseUrl,
      );
      expect(posts, hasLength(3));
      expect(hasNextPage, isTrue);
      final Post post = posts.first;
      expect(post.id, yerfPostId('mincmary', 'aci2.jpg'));
      expect(post.uploaderName, 'Mary Minch');
      expect(post.file, 'https://yerf.metafur.org/mincmary/aci2.jpg');
      expect(post.sample, post.file);
      expect(
        post.preview,
        'https://yerf.metafur.org/thumb/131/180/mincmary/aci2.jpg',
      );
      expect(post.width, 131);
      expect(post.height, 180);
      expect(post.ext, 'jpg');
      expect(post.rating, Rating.s);
      expect(
        post.description,
        'Coloured version of a commission I did. Aci is property '
        'of and © M. Carpenter',
      );
      // The div.info date link: 2003-02-21.
      expect(post.createdAt, DateTime.utc(2003, 2, 21));
      expect(post.tags, {'general': <String>[]});
      expect(post.score, 0);
      expect(post.sources, ['https://yerf.metafur.org/mincmary']);
    });

    test('maps gif works and later dates', () {
      final (:posts, :hasNextPage, totalPages: _) = yerfListPageFromHtml(
        loadHtml('artist-mincmary.html'),
        baseUrl: yerfBaseUrl,
      );
      expect(hasNextPage, isTrue);
      final Post post = posts[1];
      expect(post.id, yerfPostId('mincmary', 'alior.gif'));
      expect(post.ext, 'gif');
      expect(post.description, contains('Oranges!'));
      expect(post.createdAt, DateTime.utc(2003, 8, 4));
      expect(posts[2].createdAt, DateTime.utc(2000, 1, 15));
    });

    test('reads the artist name from the gallery title', () {
      expect(
        yerfArtistNameFromHtml(loadHtml('artist-mincmary.html')),
        'Mary Minch',
      );
      expect(yerfArtistNameFromHtml(loadHtml('front.html')), isNull);
    });
  });

  group('front page mapping', () {
    test('maps featured works without dates or descriptions', () {
      final (:posts, :hasNextPage, totalPages: _) = yerfListPageFromHtml(
        loadHtml('front.html'),
        baseUrl: yerfBaseUrl,
      );
      expect(posts, hasLength(3));
      expect(hasNextPage, isFalse);
      final Post post = posts.first;
      expect(post.id, yerfPostId('lumarie', 'psiamese.jpg'));
      expect(post.uploaderName, 'Marie Lu (P.I. BlueAngel)');
      expect(post.file, 'https://yerf.metafur.org/lumarie/psiamese.jpg');
      expect(
        post.preview,
        'https://yerf.metafur.org/thumb/138/180/lumarie/psiamese.jpg',
      );
      expect(post.width, 138);
      expect(post.height, 180);
      expect(post.rating, Rating.s);
      expect(post.description, isEmpty);
      // No date on the front page: the epoch.
      expect(post.createdAt, DateTime.fromMillisecondsSinceEpoch(0));
      expect(post.sources, ['https://yerf.metafur.org/lumarie']);
    });
  });

  group('artist index mapping', () {
    test('maps index entries in page order', () {
      final List<YerfArtist> artists = yerfArtistsFromHtml(
        loadHtml('artists.html'),
      );
      expect(artists, hasLength(8));
      expect(artists.first, (
        slug: 'magnann',
        name: 'A. Ann Magnotte (KrazyKlaws)',
      ));
      expect(artists.last, (slug: 'addison', name: 'Addison'));
      expect(artists.map((a) => a.slug), contains('grotabe'));
    });
  });

  group('ids, hosts and links', () {
    test('hashes work ids stably', () {
      expect(
        yerfPostId('mincmary', 'aci2.jpg'),
        yerfPostId('mincmary', 'aci2.jpg'),
      );
      expect(
        yerfPostId('mincmary', 'aci2.jpg'),
        isNot(yerfPostId('mincmary', 'alior.gif')),
      );
      expect(
        yerfPostId('mincmary', 'aci2.jpg'),
        isNot(yerfPostId('lumarie', 'aci2.jpg')),
      );
      expect(yerfPostId('mincmary', 'aci2.jpg'), greaterThan(0));
    });

    test('detects yerf hosts', () {
      expect(isYerfHost('https://yerf.metafur.org'), isTrue);
      expect(isYerfHost('https://www.yerf.metafur.org'), isTrue);
      expect(isYerfHost('https://metafur.org'), isFalse);
      expect(isYerfHost('https://e621.net'), isFalse);
    });

    test('parses work and gallery links', () {
      expect(parseYerfLink('https://yerf.metafur.org/mincmary/aci2.jpg'), (
        kind: 'work',
        slug: 'mincmary',
        file: 'aci2.jpg',
      ));
      expect(
        parseYerfLink('https://yerf.metafur.org/view/lumarie/psiamese.jpg'),
        (kind: 'work', slug: 'lumarie', file: 'psiamese.jpg'),
      );
      expect(parseYerfLink('https://yerf.metafur.org/mincmary'), (
        kind: 'gallery',
        slug: 'mincmary',
        file: null,
      ));
      expect(parseYerfLink('https://yerf.metafur.org/yerfartists'), isNull);
      expect(parseYerfLink('https://yerf.metafur.org/'), isNull);
      expect(parseYerfLink('https://e621.net/posts/1'), isNull);
      expect(parseYerfLink('not a link'), isNull);
    });

    test('builds canonical work and gallery URLs', () {
      expect(
        yerfWorkUrl('mincmary', 'aci2.jpg'),
        'https://yerf.metafur.org/mincmary/aci2.jpg',
      );
      expect(yerfGalleryUrl('mincmary'), 'https://yerf.metafur.org/mincmary');
    });
  });

  group('preset and status', () {
    test('has a preset and a green guest status', () {
      final SourcePreset? preset = sourcePresetForHost(
        'https://yerf.metafur.org',
      );
      expect(preset, isNotNull);
      expect(preset!.name, 'Yerf Archive');
      expect(preset.isYerf, isTrue);
      expect(preset.isPhilomena, isFalse);
      expect(
        identityStatus(
          const Identity(
            id: 1,
            host: 'https://yerf.metafur.org',
            username: null,
            headers: null,
          ),
        ),
        IdentityStatus.ok,
      );
    });
  });

  group('PostClient and UserClient through a local server', () {
    late HttpServer server;
    late PostClient client;
    late UserClient users;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        request.response.headers.contentType = ContentType.html;
        switch (request.uri.path) {
          case '/':
            request.response.write(loadHtml('front.html'));
          case '/mincmary':
            request.response.write(loadHtml('artist-mincmary.html'));
          case '/lumarie':
            request.response.write(
              '<title>Marie Lu - Yerf Historical Archive</title>'
              '<ul class="thumbs gallery"><li>'
              '<a href=/lumarie/psiamese.jpg>'
              '<img src=/thumb/138/180/lumarie/psiamese.jpg '
              'width=138 height=180 '
              'alt="psiamese.jpg by Marie Lu"></a>'
              'A Siamese cat study.'
              '<div class=info>psiamese.jpg - '
              '<a href=/date/1998-01-02>1998-01-02</a></div></ul>',
            );
          case '/yerfartists':
            request.response.write(loadHtml('artists.html'));
          default:
            request.response.statusCode = HttpStatus.notFound;
            request.response.write('not found');
        }
        await request.response.close();
      });
      const Identity identity = Identity(
        id: 1,
        host: 'https://yerf.metafur.org',
        username: null,
        headers: null,
      );
      // The Dio talks to the local server; the identity host is
      // what the client branches on.
      final Dio dio = Dio(
        BaseOptions(baseUrl: 'http://127.0.0.1:${server.port}'),
      );
      client = PostClient(
        dio: dio,
        pools: PoolClient(dio: dio, identity: identity),
        traits: ValueNotifier(
          const Traits(
            id: 1,
            userId: null,
            denylist: [],
            homeTags: '',
            avatar: null,
            perPage: null,
          ),
        ),
        identity: identity,
      );
      users = UserClient(dio: dio, identity: identity);
    });

    tearDown(() async {
      await server.close(force: true);
      client.dio.close();
    });

    test('shows the front page for an empty query', () async {
      final List<Post> posts = await client.page(query: {'tags': ''});
      expect(posts, hasLength(3));
      expect(posts.first.id, yerfPostId('lumarie', 'psiamese.jpg'));
      // Infinite scroll re-fetches the rotating front page and
      // appends only unseen works: the static fixture repeats
      // the same set, so page 2 dedupes to empty instead of
      // duplicating the grid.
      expect(await client.page(page: 2, query: {'tags': ''}), isEmpty);
    });

    test('opens an artist gallery by slug and by user: scope', () async {
      final List<Post> bySlug = await client.page(query: {'tags': 'mincmary'});
      expect(bySlug, hasLength(3));
      expect(bySlug.first.uploaderName, 'Mary Minch');
      final List<Post> byUser = await client.page(
        query: {'tags': 'user:mincmary'},
      );
      expect(byUser, hasLength(3));
      expect(byUser.first.id, bySlug.first.id);
      // Page 2 of the gallery re-fetches with ?page=2 (the
      // fixture stands in for it here).
      final List<Post> page2 = await client.page(
        page: 2,
        query: {'tags': 'mincmary'},
      );
      expect(page2, hasLength(3));
    });

    test('throws a readable error for a multi-term search', () async {
      expect(
        () => client.page(query: {'tags': 'mary minch'}),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('no search'),
          ),
        ),
      );
    });

    test('serves a listed work from the cache, and nothing else', () async {
      final List<Post> posts = await client.page(query: {'tags': ''});
      final Post cached = await client.get(id: posts.first.id);
      expect(cached.id, posts.first.id);
      expect(cached.file, posts.first.file);
      expect(
        () => client.get(id: 12345),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('not loaded yet'),
          ),
        ),
      );
    });

    test('enriches a front-page partial from the artist gallery', () async {
      final List<Post> posts = await client.page(query: {'tags': ''});
      expect(posts.first.description, isEmpty);
      final Post detail = await client.get(id: posts.first.id);
      expect(detail.description, contains('Siamese cat'));
      expect(detail.createdAt, DateTime.utc(1998, 1, 2));
      expect(detail.uploaderName, contains('Marie Lu'));
    });

    test('lists the artist index', () async {
      final List<YerfArtist> artists = await client.yerfArtists();
      expect(artists, hasLength(8));
      expect(artists.first.slug, 'magnann');
    });

    test('loads an artist profile from the gallery page', () async {
      final User user = await users.getByName(name: 'mincmary');
      expect(user.name, 'Mary Minch');
      expect(user.id, 0);
      expect(user.avatarUrl, isNull);
    });

    test('throws for an unknown artist', () async {
      expect(
        () => users.getByName(name: 'nosuchartist'),
        throwsA(isA<UnsupportedError>()),
      );
      expect(() => users.get(id: 1), throwsA(isA<UnsupportedError>()));
    });

    test('throws for unsupported actions', () async {
      expect(
        () => client.vote(id: 1, upvote: true, replace: true),
        throwsUnsupportedError,
      );
      expect(() => client.favorites(), throwsUnsupportedError);
      expect(() => client.addFavorite(1), throwsUnsupportedError);
      expect(() => client.removeFavorite(1), throwsUnsupportedError);
    });
  });
}
