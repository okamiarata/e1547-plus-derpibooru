import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/data/link.dart' as app_link;
import 'package:e1547/comment/comment.dart';
import 'package:e1547/flag/flag.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/reply/reply.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/post_link.dart';
import 'package:e1547/studio/data/tag_sync.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/ticket/ticket.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/upload/upload.dart';
import 'package:e1547/user/user.dart';
import 'package:e1547/wiki/wiki.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Tailspace Custom Host compatibility tests.
///
/// Fixtures in `test/post/data/fixtures/tailspace/` follow the
/// verified live shapes (browse cards, JSON-LD comic detail,
/// RSS item) captured during research. Tailspace deliberately
/// has no preset: it only works as a manually added Custom
/// Host, so the no-preset assertion is part of the contract.
void main() {
  setUpAll(initializeTestApp);

  String load(String name) =>
      File('test/post/data/fixtures/tailspace/$name').readAsStringSync();

  group('list parsing', () {
    test('cards map rating/artist/stats, ads skipped, deduped', () {
      final result = tailspaceListPageFromHtml(load('browse.html'));
      expect(result.posts.map((post) => post.id), [101, 102]);
      expect(result.hasNextPage, isTrue);

      final Post safeIsh = result.posts.first;
      expect(safeIsh.rating, Rating.q);
      expect(safeIsh.uploaderName, 'AliceArtist');
      expect(safeIsh.score, 345);
      expect(safeIsh.commentCount, 6);
      expect(safeIsh.tags['general'], ['female']);
      expect(safeIsh.tags['artist'], ['aliceartist']);
      expect(safeIsh.file, contains('/comics/101/thumbnail-3x.jpg'));
      expect(safeIsh.sources.first, 'https://tailspace.com/c/Safe%20Tale');
      expect(isTailspacePartialPost(safeIsh), isTrue);
      expect(safeIsh.relationships.hasChildren, isTrue);
      expect(safeIsh.relationships.children, isEmpty);

      final Post explicit = result.posts.last;
      expect(explicit.rating, Rating.e);
      expect(explicit.uploaderName, 'BobArtist');
      expect(explicit.score, 9);
    });

    test('no next page when the range reaches the total', () {
      final result = tailspaceListPageFromHtml(
        load('browse.html').replaceAll('of 120', 'of 60'),
      );
      expect(result.hasNextPage, isFalse);
    });
  });

  group('detail parsing', () {
    test('parent cover plus ordered child pages', () {
      final List<Post> posts = tailspaceComicPostsFromDetailHtml(
        load('detail.html'),
      );
      expect(posts, hasLength(3));
      final Post parent = posts.first;
      expect(parent.id, 7739);
      expect(parent.rating, Rating.e);
      expect(parent.uploaderName, 'AndromedaNSFW');
      expect(parent.score, 123);
      expect(parent.commentCount, 4);
      expect(parent.createdAt, DateTime.parse('2026-10-24'));
      expect(parent.tags['general'], containsAll(['male', 'anthro', 'cat']));
      expect(parent.file, contains('/comics/7739/thumbnail-3x.jpg'));
      expect(parent.preview, contains('/comics/7739/thumbnail-2x.webp'));
      expect(isTailspacePartialPost(parent), isFalse);

      final List<int> childIds = parent.relationships.children;
      expect(childIds, [
        tailspaceChildPostId(7739, 0),
        tailspaceChildPostId(7739, 1),
      ]);
      final Post firstPage = posts[1];
      expect(
        firstPage.file,
        'https://pics.tailspace.com/comics/7739/aaa111.jpg',
      );
      expect(
        firstPage.preview,
        'https://pics.tailspace.com/comics/7739/aaa111-mini.jpg',
      );
      expect(firstPage.relationships.parentId, 7739);
      // Served mini extension is preserved: reconstructing
      // -mini.jpg for a -mini.webp page 404s in Children.
      expect(posts[2].preview, endsWith('/bbb222-mini.webp'));
      expect(posts[2].file, endsWith('/bbb222.webp'));
      // Detail parse populates the shared cache, so a second
      // client (feed detail override) knows child thumbnails.
      expect(tailspacePostCache[childIds.first]?.preview, firstPage.preview);
      expect(tailspaceDecodeChildPostId(childIds.first)?.comicId, 7739);
      expect(tailspaceDecodeChildPostId(childIds.first)?.pageIndex, 0);
    });

    test('page dimensions come from img width/height', () {
      final List<Post> posts = tailspaceComicPostsFromDetailHtml(
        load('detail.html').replaceAll(
          '<img src="https://pics.tailspace.com/comics/7739/aaa111-mini.jpg" alt="page 1">',
          '<img src="https://pics.tailspace.com/comics/7739/aaa111-mini.jpg" '
              'width="800" height="1200" alt="page 1">',
        ),
      );
      expect(posts[1].width, 800);
      expect(posts[1].height, 1200);
    });

    test('Safe-ish detail is questionable, never safe', () {
      final List<Post> posts = tailspaceComicPostsFromDetailHtml(
        load('detail.html').replaceAll('Rating Explicit', 'Rating Safe-ish'),
      );
      expect(posts.first.rating, Rating.q);
      expect(posts.every((post) => post.rating != Rating.s), isTrue);
    });

    test('dated saved-comics card is still a partial parent', () {
      final Post card = tailspaceListPageFromHtml(
        load('browse.html'),
      ).posts.first.copyWith(createdAt: DateTime.utc(2026, 12, 1));
      expect(card.relationships.children, isEmpty);
      expect(isTailspacePartialPost(card), isTrue);
    });

    test('detail stating pages but serving none throws', () {
      final String html = load(
        'detail.html',
      ).replaceAll(RegExp(r'<img src="https://pics[^>]*page [12][^>]*>'), '');
      expect(
        () => tailspaceComicPostsFromDetailHtml(html),
        throwsA(
          isA<TailspaceException>().having(
            (error) => error.message,
            'message',
            contains('without its 2 pages'),
          ),
        ),
      );
    });

    test('unavailable detail throws readably', () {
      expect(
        () => tailspaceComicPostsFromDetailHtml('<html><body>gone</body>'),
        throwsA(isA<TailspaceException>()),
      );
    });

    test('RSS items are explicit partial parents', () {
      final List<Post> posts = tailspaceRssPosts(load('rss.xml'));
      expect(posts, hasLength(1));
      final Post post = posts.single;
      expect(post.id, 7739);
      expect(post.rating, Rating.e);
      expect(post.uploaderName, 'AndromedaNSFW');
      expect(post.description, contains('Till Tampering'));
      expect(post.tags['general'], contains('size_difference'));
      // Children are not known yet, so the parent is partial
      // even though RSS carries a real date.
      expect(isTailspacePartialPost(post), isTrue);
    });

    test('artist page confirms the username and avatar', () {
      final User? user = tailspaceUserFromArtistHtml(
        load('artist.html'),
        username: 'AliceArtist',
      );
      expect(user?.name, 'AliceArtist');
      expect(user?.avatarUrl, contains('profile-photos/alice.jpg'));
      expect(
        tailspaceUserFromArtistHtml(load('artist.html'), username: 'Nobody'),
        isNull,
      );
    });
  });

  group('search translation', () {
    test('browse, text, artist, id, parent, tag and rating', () {
      expect(tailspaceSearchQuery('').kind, TailspaceQueryKind.browse);
      final TailspaceSearchQuery text = tailspaceSearchQuery('cute_cat');
      expect(text.kind, TailspaceQueryKind.browse);
      expect(text.text, 'cute cat');

      final TailspaceSearchQuery artist = tailspaceSearchQuery(
        'user:AliceArtist',
      );
      expect(artist.kind, TailspaceQueryKind.artist);
      expect(artist.artist, 'AliceArtist');
      expect(tailspaceSearchQuery('id:7739').comicId, 7739);
      expect(
        tailspaceSearchQuery('parent:7739').kind,
        TailspaceQueryKind.children,
      );
      expect(tailspaceSearchQuery('tag:42').tagId, 42);
      // Unknown tag name: honest error, never an invented id.
      expect(
        () => tailspaceSearchQuery('tag:unknowntagxyz'),
        throwsA(isA<TailspaceException>()),
      );
      // Learned from a served tag link, name resolves to id.
      registerTailspaceTagId('anal', 5);
      expect(tailspaceSearchQuery('tag:anal').tagId, 5);
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('Nick tag:5 -tag:799 order:rank'),
          page: 2,
        ),
        allOf(
          contains('search=Nick'),
          contains('tag=5'),
          contains('excludeTag=799'),
          contains('sort=score-%28popularity%29'),
          contains('page=2'),
        ),
      );
      // Multiple tags repeat the parameter, never collapse.
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('tag:5 tag:62 -tag:799 -tag:800'),
          page: 1,
        ),
        contains('tag=5&tag=62'),
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('tag:5 -tag:799 -tag:800'),
          page: 1,
        ),
        contains('excludeTag=799&excludeTag=800'),
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('tag:anal -tag:799'),
          page: 1,
        ),
        containsPair('excludeTag', [799]),
      );
      expect(tailspaceSearchQuery('rating:q').rating, 'q');
      expect(tailspaceSearchQuery('rating:e').rating, 'e');
      // Hot is popular: browse?sort=score-(popularity).
      expect(tailspaceSearchQuery('order:rank').sort, 'score-(popularity)');
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('rating:q order:trending'),
          page: 2,
        ),
        containsPair('sfwOnly', 'true'),
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('order:trending'),
          page: 1,
        ),
        containsPair('sort', 'trending'),
      );
    });

    test('rating:s error and fav: saved comics', () {
      expect(
        () => tailspaceSearchQuery('rating:s'),
        throwsA(
          isA<TailspaceException>().having(
            (error) => error.message,
            'message',
            contains('no Safe tier'),
          ),
        ),
      );
      final fav = tailspaceSearchQuery('fav:alice');
      expect(fav.kind, TailspaceQueryKind.favorites);
      expect(fav.artist, 'alice');
      expect(
        tailspaceSavedComicsUrl('alice', page: 2),
        'https://tailspace.com/user/alice/liked/comics?page=2',
      );
      expect(
        tailspaceLikedUrl('alice'),
        'https://tailspace.com/user/alice/liked',
      );
      expect(
        tailspaceLikedPostsUrlFromHtml(
          '<a href="/user/alice/liked/comics">167 comics</a>'
          '<a href="/user/alice/liked/posts">3 posts</a>'
          '<a href="/user/bob/liked/posts">other</a>',
          username: 'alice',
        ),
        'https://tailspace.com/user/alice/liked/posts',
      );
    });

    test('host, links, no preset and guest status', () {
      expect(isTailspaceHost('https://tailspace.com'), isTrue);
      expect(isTailspaceHost('tailspace.com'), isTrue);
      expect(isTailspaceHost('https://www.tailspace.com'), isTrue);
      expect(isTailspaceHost('https://example.com'), isFalse);

      // The contract: compatibility only, never a preset.
      expect(
        sourcePresets.any(
          (preset) =>
              isTailspaceHost(preset.host) ||
              preset.name.toLowerCase().contains('tailspace'),
        ),
        isFalse,
      );

      const Identity identity = Identity(
        id: 1,
        host: 'https://tailspace.com',
        username: null,
        headers: null,
      );
      expect(identityStatus(identity), IdentityStatus.ok);
      const Identity named = Identity(
        id: 2,
        host: 'https://tailspace.com',
        username: 'alice',
        headers: null,
      );
      expect(identityStatus(named), IdentityStatus.warning);

      final TailspaceLink? comic = parseTailspaceLink(
        'https://tailspace.com/c/Till%20Tampering',
      );
      expect(comic?.kind, 'comic');
      expect(comic?.title, 'Till Tampering');
      final TailspaceLink? artist = parseTailspaceLink(
        'https://tailspace.com/artist/AliceArtist',
      );
      expect(artist?.kind, 'artist');
      expect(artist?.username, 'AliceArtist');
      expect(
        parseTailspaceLink(
          'https://tailspace.com/artist/AliceArtist/post/9',
        )?.kind,
        'post',
      );

      final app_link.Link? appLink = const app_link.TailspaceLinkParser().parse(
        'https://tailspace.com/c/Till%20Tampering',
      );
      expect(appLink?.type, app_link.LinkType.post);
      expect(appLink?.host, 'https://tailspace.com');

      expect(uploaderSearchTag('https://tailspace.com', 'Alice'), 'user:Alice');
      final parsed = parsePublishedPostUrl(
        'https://tailspace.com/c/Till%20Tampering',
      );
      expect(parsed?.host, 'tailspace.com');
    });
  });

  group('posts', () {
    test('browse-posts cards media text artist rating pool', () {
      final result = tailspacePostsPageFromHtml(
        '<html><body>'
        '<div><a href="/artist/Jackaloo/post/4913">Wishlist</a>'
        '<span>Jackaloo</span><p>Optional text</p>'
        '<img src="https://pics.tailspace.com/post-media/abc-mini.jpg"></div>'
        '<div><a href="/artist/Neo/post/4910">Requests</a>'
        '<span>Neo</span><p>Explicit NSFW text</p></div>'
        '</body></html>',
      );
      expect(result.posts.length, 2);
      expect(result.posts.first.id, tailspacePostSyntheticId(4913));
      expect(result.posts.first.uploaderName, 'Jackaloo');
      expect(result.posts.first.file, contains('post-media/abc.jpg'));
      expect(result.posts.last.preview, isNull);
      expect(result.posts.last.rating, Rating.e);
      expect(result.posts.last.tags['general'], contains('text_post'));
      final comic = tailspaceListPageFromHtml(load('browse.html')).posts.first;
      expect(comic.pools, [comic.id]);
      expect(tailspacePoolFromPost(comic).postCount, greaterThan(0));
    });
    test('post detail and link', () {
      final link = parseTailspaceLink(
        'https://tailspace.com/artist/Jackaloo/post/4913',
      );
      expect(link?.kind, 'post');
      expect(link?.postId, 4913);
      final post = tailspacePostDetailFromHtml(
        '<html><head><meta property="og:description" content="Body">'
        '</head><body><h1>Wishlist</h1>'
        '<img src="https://pics.tailspace.com/post-media/abc-mini.jpg">'
        '</body></html>',
        artist: 'Jackaloo',
        postId: 4913,
      );
      expect(post.description, contains('Wishlist'));
      expect(
        post.sources.first,
        'https://tailspace.com/artist/Jackaloo/post/4913',
      );
    });
  });

  group('client', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://tailspace.com',
      username: null,
      headers: null,
    );

    PostClient postClient(_FakeAdapter adapter) => PostClient(
      dio: _dio(adapter),
      pools: PoolClient(dio: _dio(adapter), identity: identity),
      traits: ValueNotifier<Traits>(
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

    test('home browse paginates deduped, rating:e filters', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/browse' ||
              options.uri.path == '/browse-posts',
          (options) => _html(
            options.uri.queryParameters['page'] == '2'
                ? load('browse.html').replaceAll('101', '103')
                : load('browse.html'),
          ),
        ),
      ]);
      final PostClient client = postClient(adapter);
      expect((await client.page()).map((post) => post.id), [101, 102]);
      expect((await client.page(page: 2)).map((post) => post.id), [103]);
      expect(
        adapter.requests.every(
          (options) => !options.uri.path.startsWith('/api/'),
        ),
        isTrue,
      );

      final PostClient explicitClient = postClient(adapter);
      final List<Post> explicit = await explicitClient.page(
        query: {'tags': 'rating:e'},
      );
      expect(explicit.map((post) => post.id), [102]);
    });

    test('detail, child get, parent children and byIds', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/browse' ||
              options.uri.path == '/browse-posts',
          (_) => _html(load('browse.html')),
        ),
        (
          (options) => options.uri.path.startsWith('/c/'),
          (_) => _html(load('detail.html')),
        ),
      ]);
      final PostClient client = postClient(adapter);
      await client.page();
      final Post parent = await client.get(id: 7739);
      expect(parent.relationships.children, hasLength(2));
      final int childId = parent.relationships.children.first;
      final Post child = await client.get(id: childId);
      expect(child.id, childId);
      expect(child.relationships.parentId, 7739);
      final List<Post> children = await client.page(
        query: {'tags': 'parent:7739 order:id'},
      );
      expect(children.map((post) => post.id), parent.relationships.children);
      final List<Post> found = await client.byIds(ids: [7739]);
      expect(found.map((post) => post.id), [7739]);
    });

    test('artist page, HTTP errors and /api/ refusal', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/artist/AliceArtist',
          (_) => _html('${load('artist.html')}${load('browse.html')}'),
        ),
      ]);
      final PostClient client = postClient(adapter);
      final List<Post> posts = await client.page(
        query: {'tags': 'user:AliceArtist'},
      );
      expect(posts.map((post) => post.id), [101, 102]);
      expect(
        await client.page(query: {'tags': 'user:AliceArtist'}, page: 2),
        isEmpty,
      );

      for (final (int status, String needle) in [
        (404, 'could not find'),
        (403, 'blocked'),
        (429, 'rate-limited'),
        (503, 'HTTP 503'),
      ]) {
        final _FakeAdapter errorAdapter = _FakeAdapter([
          ((_) => true, (_) => _html('error', status: status)),
        ]);
        await expectLater(
          () async => postClient(errorAdapter).page(),
          throwsA(
            isA<TailspaceException>().having(
              (error) => error.message,
              'message',
              contains(needle),
            ),
          ),
          reason: 'HTTP $status',
        );
      }

      await expectLater(
        () async => tailspaceHtmlGet(_dio(adapter), '/api/search-post-tags'),
        throwsA(isA<TailspaceException>()),
      );
    });

    test('favorites merge liked posts and saved comics', () async {
      const Identity signedIn = Identity(
        id: 7,
        host: 'https://tailspace.com',
        username: 'alice',
        headers: {'Cookie': 'session=test-session'},
      );
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/user/alice/liked/comics',
          (_) => _html(
            load('browse.html').replaceFirst(
              '<span>12 pages',
              '<time datetime="2026-12-01"></time><span>12 pages',
            ),
          ),
        ),
        (
          (options) => options.uri.path == '/user/alice/liked',
          (_) => _html(
            '<html><body>'
            '<a href="/user/alice/liked/comics">2 comics</a>'
            '<a href="/user/alice/liked/posts">1 posts</a>'
            '</body></html>',
          ),
        ),
        (
          (options) => options.uri.path == '/user/alice/liked/posts',
          (_) => _html(
            '<html><body><div>'
            '<a href="/artist/Jackaloo/post/4913">Wishlist</a>'
            '<span>Jackaloo</span>'
            '<img srcset="https://pics.tailspace.com/post-media/'
            'abc-mini.jpg 400w">'
            '</div></body></html>',
          ),
        ),
        (
          (options) => options.uri.path.startsWith('/c/'),
          (_) => _html(load('detail.html').replaceAll('7739', '101')),
        ),
      ]);
      final PostClient client = PostClient(
        dio: _dio(adapter),
        pools: PoolClient(dio: _dio(adapter), identity: signedIn),
        traits: ValueNotifier<Traits>(
          const Traits(
            id: 1,
            userId: null,
            denylist: [],
            homeTags: '',
            avatar: null,
            perPage: null,
          ),
        ),
        identity: signedIn,
      );
      final List<Post> favorites = await client.favorites();
      expect(favorites.map((post) => post.id), [
        tailspacePostSyntheticId(4913),
        101,
        102,
      ]);
      expect(favorites.every((post) => post.isFavorited), isTrue);
      expect(favorites.first.preview, contains('post-media/abc-mini.jpg'));
      expect(
        adapter.requests.every(
          (options) => !options.uri.path.startsWith('/api/'),
        ),
        isTrue,
      );
      // The dated saved-comics card must not block the detail
      // read: opening its pool lists the pages.
      final List<Post> children = await client.page(
        query: {'tags': 'parent:101 order:id'},
      );
      expect(children, hasLength(2));
    });

    test('guest writes guard before network', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final PostClient client = postClient(adapter);
      expect(() => client.addFavorite(1), throwsUnsupportedError);
      expect(() => client.removeFavorite(1), throwsUnsupportedError);
      await expectLater(
        () async => client.favorites(),
        throwsA(isA<TailspaceException>()),
      );
      expect(
        () => client.vote(id: 1, upvote: true, replace: true),
        throwsUnsupportedError,
      );
      expect(
        () => client.update(id: 1, data: const {}),
        throwsUnsupportedError,
      );
      // From-the-artist with no artist query is an honest
      // empty row, still before any network.
      expect(await client.artistRecommendations(id: 1), isEmpty);
      expect(adapter.requests, isEmpty);
    });

    test('fetch by link, user profile and availability', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/c/'),
          (_) => _html(load('detail.html')),
        ),
        (
          (options) => options.uri.path == '/artist/AliceArtist',
          (_) => _html(load('artist.html')),
        ),
        (
          (options) =>
              options.uri.path == '/browse' ||
              options.uri.path == '/browse-posts',
          (_) => _html(load('browse.html')),
        ),
      ]);
      final Dio dio = _dio(adapter);
      final Post? post = await fetchTailspacePostByLink(
        dio,
        'https://tailspace.com/c/Till%20Tampering',
      );
      expect(post?.id, 7739);
      expect(post?.relationships.children, hasLength(2));

      final UserClient users = UserClient(dio: dio, identity: identity);
      final User user = await users.getByName(name: 'AliceArtist');
      expect(user.name, 'AliceArtist');
      await expectLater(() async => users.get(id: 1), throwsUnsupportedError);
      await expectLater(() async => users.page(), throwsUnsupportedError);

      final PostClient posts = postClient(adapter);
      final AccountClient accounts = AccountClient(
        dio: dio,
        identity: identity,
        traits: posts.traits,
        postsService: posts,
      );
      await accounts.available();
      expect(await accounts.get(), isNull);
    });

    test('publication link resolves and tags sync', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/c/'),
          (_) => _html(load('detail.html')),
        ),
      ]);
      final PublicationLinkResolution resolution = await resolvePublicationLink(
        'https://tailspace.com/c/Till%20Tampering',
        dio: _dio(adapter),
      );
      expect(resolution, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          resolution as PublicationLinkResolved;
      expect(resolved.host, 'tailspace.com');
      expect(resolved.kind, 'tailspace');

      final parsedSync = parseCharacterPublicationLink(
        'https://tailspace.com/c/Till%20Tampering',
      );
      expect(parsedSync?.host, 'tailspace.com');
      expect(parsedSync?.kind, 'tailspace');
    });

    test('comic update link resolves exact page, not parent', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/c/'),
          (_) => _html(load('detail.html')),
        ),
      ]);
      final Post? post = await fetchTailspacePostByLink(
        _dio(adapter),
        'https://tailspace.com/c/Till%20Tampering#page-bbb222',
      );
      expect(post?.id, tailspaceChildPostId(7739, 1));
      expect(post?.file, endsWith('/bbb222.webp'));
      expect(post?.relationships.parentId, 7739);
      expect(
        tailspaceComicPageHash(
          'https://tailspace.com/c/Till%20Tampering#page-bbb222',
        ),
        'bbb222',
      );
      expect(
        tailspaceComicLinkWithoutPage(
          'https://tailspace.com/c/Till%20Tampering#page-bbb222',
        ),
        'https://tailspace.com/c/Till%20Tampering',
      );
    });
  });

  test('like sync targets post toggle and comic bookmark', () {
    expect(tailspaceLikeTarget(tailspacePostSyntheticId(4926)), (
      path: '/api/post-toggle-like.data',
      field: 'postId',
      id: 4926,
    ));
    expect(tailspaceLikeTarget(tailspaceChildPostId(7739, 1)), (
      path: '/api/toggle-bookmark.data',
      field: 'comicId',
      id: 7739,
    ));
    expect(tailspaceLikeTarget(7739)?.id, 7739);
    expect(tailspaceLikeTarget(60000000), isNull);
    expect(tailspaceLikeTarget(60000000, comicId: 7739)?.id, 7739);
    expect(tailspaceLikeResult({'liked': true, 'likeCount': 12}), (
      liked: true,
      likeCount: 12,
    ));
    expect(
      tailspaceLikeResult(
        '[{"_1":2},"data",{"_3":4,"_5":-5,"_1":6},"success",true,'
        '"error",{"_7":4,"_8":9},"liked","likeCount",3]',
      ),
      (liked: true, likeCount: 3),
    );
  });

  group('guards', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://tailspace.com',
      username: null,
      headers: null,
    );

    test('comments/pools/forum/wiki/tags/flags/tickets/upload', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final Dio dio = _dio(adapter);
      await expectLater(
        () async => CommentClient(dio: dio, identity: identity).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => PoolClient(dio: dio, identity: identity).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => PoolClient(dio: dio, identity: identity).get(id: 1),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TopicClient(dio: dio, identity: identity).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => ReplyClient(dio: dio).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => WikiClient(dio: dio).get(id: 1),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TagClient(dio: dio).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TagClient(dio: dio).preview(tags: 'anthro'),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TagClient(dio: dio).aliases(),
        throwsUnsupportedError,
      );
      expect(await TagClient(dio: dio).autocomplete(search: 'an'), isEmpty);
      await expectLater(
        () async => FlagClient(dio: dio).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => FlagClient(dio: dio).create(1, 'other'),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TicketClient(
          dio: dio,
        ).create(type: TicketType.user, item: 1, reason: 'test'),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => UploadClient(dio: dio, identity: identity).uploadPhilomena(
          file: MultipartFile.fromString('x', filename: 'x.png'),
          tags: const ['safe'],
        ),
        throwsUnsupportedError,
      );
      expect(adapter.requests, isEmpty);
    });
  });
}

Dio _dio(_FakeAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'https://tailspace.com'))
      ..httpClientAdapter = adapter;

ResponseBody _html(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final List<
    (bool Function(RequestOptions), ResponseBody Function(RequestOptions))
  >
  handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final (bool Function(RequestOptions) test, handler) in handlers) {
      if (test(options)) return handler(options);
    }
    return _html('not found', status: 404);
  }

  @override
  void close({bool force = false}) {}
}
