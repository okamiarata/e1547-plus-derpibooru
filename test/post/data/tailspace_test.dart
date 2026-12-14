import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/data/link.dart' as app_link;
import 'package:e1547/client/client.dart';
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
import 'package:e1547/studio/data/tailspace_feed.dart';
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
      // Served mini extension is preserved for the preview,
      // but a -mini.webp thumb is transcoded from a jpg full
      // page: deriving bbb222.webp 404s every pool page
      // (feed Open pool, “A Tale of Tails - Chapter 8”).
      expect(posts[2].preview, endsWith('/bbb222-mini.webp'));
      expect(posts[2].sample, endsWith('/bbb222.jpg'));
      expect(posts[2].file, endsWith('/bbb222.jpg'));
      // Detail parse populates the shared cache, so a second
      // client (feed detail override) knows child thumbnails.
      expect(tailspacePostCache[childIds.first]?.preview, firstPage.preview);
      expect(tailspaceDecodeChildPostId(childIds.first)?.comicId, 7739);
      expect(tailspaceDecodeChildPostId(childIds.first)?.pageIndex, 0);
    });

    test('full media URL maps transcoded minis to jpg', () {
      expect(
        tailspaceFullMediaUrl(
          'https://pics.tailspace.com/comics/1/token-mini.webp',
        ),
        'https://pics.tailspace.com/comics/1/token.jpg',
      );
      expect(
        tailspaceFullMediaUrl(
          'https://pics.tailspace.com/post-media/token-mini.avif?x=1',
        ),
        'https://pics.tailspace.com/post-media/token.jpg?x=1',
      );
      expect(
        tailspaceFullMediaUrl(
          'https://pics.tailspace.com/post-media/token-mini.gif',
        ),
        'https://pics.tailspace.com/post-media/token.gif',
      );
      expect(tailspaceFullMediaUrl(null), isNull);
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

    test('previous/next chapter links land in description', () {
      final List<Post> posts = tailspaceComicPostsFromDetailHtml(
        load('detail.html').replaceAll(
          '</body>',
          '<a href="/c/Chapter%201">Previous chapter</a>'
              '<a href="/c/Chapter%203" aria-label="Next chapter">›</a>'
              '</body>',
        ),
      );
      expect(
        posts.first.description,
        contains('Previous chapter: https://tailspace.com/c/Chapter%201'),
      );
      expect(
        posts.first.description,
        contains('Next chapter: https://tailspace.com/c/Chapter%203'),
      );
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

    test('detail without page images reads pages from .data', () {
      final String html = load(
        'detail.html',
      ).replaceAll(RegExp(r'<img src="https://pics[^>]*page [12][^>]*>'), '');
      final List<Post> posts = tailspaceComicPostsFromDetailHtml(
        html,
        dataText:
            '[{"_1": 2}, "pages", [3, 13], {"_4": 5, "_6": 7, "_8": 9, "_10": 11}, "token", "aaa111", "pageNumber", 1, "widthPx", 800, "heightPx", 1200, 1200, {"_4": 14, "_6": 15, "_8": 16, "_10": 17}, "bbb222", 2, 700, 1000]',
      );
      expect(posts, hasLength(3));
      expect(posts[1].preview, endsWith('/aaa111-mini.webp'));
      expect(posts[1].file, endsWith('/aaa111.jpg'));
      expect(posts[1].width, 800);
      expect(posts[2].height, 1000);
      expect(posts.first.relationships.children, hasLength(2));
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

    test('own user profile data parses without an artist page', () {
      // Slot-table shape of /user/<name>.data (HAR
      // tailspace-my-profile 2026-12-10): the own account
      // is a user, not an artist, so /artist/<name> 404s.
      final User? user = tailspaceUserFromProfileData(
        '[{"_1":2},"data",{"_3":4,"_5":6,"_7":8,"_9":10},'
        '"user",{"_11":12,"_13":14,"_15":16,"_17":18,"_19":20},'
        '"userParam","someuser","notFound",false,'
        '"savedLikedCount",3,"username","someuser",'
        '"bio","Hello there","profilePictureToken","abc123",'
        '"postCount",2,"comicCount",1]',
        username: 'someuser',
      );
      expect(user?.name, 'someuser');
      expect(user?.about?.bio, 'Hello there');
      expect(
        user?.avatarUrl,
        'https://pics.tailspace.com/profile-photos/abc123.jpg',
      );
      expect(user?.stats?.favoriteCount, 3);
      expect(user?.stats?.postUploadCount, 3);
      expect(
        tailspaceUserFromProfileData(
          '[{"_1":2},"data",{"_3":4,"_5":6},"user",{},'
          '"notFound",true]',
          username: 'someuser',
        ),
        isNull,
      );
    });
  });

  group('search translation', () {
    test('browse, text, artist, id, parent, tag and rating', () {
      expect(tailspaceSearchQuery('').kind, TailspaceQueryKind.browse);
      expect(
        tailspaceSearchQuery('tailspace:home').kind,
        TailspaceQueryKind.home,
      );
      expect(
        ClientFactory()
            .createDefaultTraits(
              const Identity(
                id: 9,
                host: 'https://tailspace.com',
                username: null,
                headers: null,
              ),
            )
            .homeTags,
        'tailspace:home',
      );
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
      // HAR 2026-12-10: opening a comic tag reads
      // `browse.data?tag=127` (goat).
      expect(tailspaceSearchQuery('tag:127').tagId, 127);
      expect(tailspaceSearchQuery('tag:8').tagId, 8);
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('finished:true'),
          page: 1,
        ),
        contains('finishedOnly=true'),
      );
      // HAR 2026-12-10: a post folder/collection reads the
      // artist gallery tab with `collection=<id>`.
      final TailspaceSearchQuery collection = tailspaceSearchQuery(
        'user:JedaySkayVoker collection:13',
      );
      expect(collection.kind, TailspaceQueryKind.artist);
      expect(collection.collectionId, 13);
      expect(
        tailspaceArtistCollectionUrl('JedaySkayVoker', 13),
        'https://tailspace.com/artist/JedaySkayVoker'
        '?tab=gallery&collection=13',
      );
      // HAR 2026-12-10: feed post opens
      // `/artist/<name>/post/<id>`.
      final TailspaceLink? postLink = parseTailspaceLink(
        'https://tailspace.com/artist/JedaySkayVoker/post/4917',
      );
      expect(postLink?.kind, 'post');
      expect(postLink?.postId, 4917);
      // Unknown tag name filters posts by name (HAR
      // `browse-posts.data?tag=suit`), never an invented id.
      expect(tailspaceSearchQuery('tag:suit').tagNames, ['suit']);
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('tag:suit'),
          page: 1,
        ),
        contains('tag=suit'),
      );
      // HAR 2026-12-10: posts include/exclude tags by name
      // (`browse-posts.data?tag=solo` and
      // `browse-posts.data?excludeTag=solo`).
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('tag:solo'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts?tag=solo',
      );
      expect(tailspaceSearchQuery('-tag:solo').excludeTagNames, ['solo']);
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('-tag:solo'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts?excludeTag=solo',
      );
      expect(
        tailspacePostsQueryParameters(
          query: tailspaceSearchQuery('-tag:solo'),
          page: 1,
        ),
        containsPair('excludeTag', ['solo']),
      );
      // Comics exclude numeric ids only; an unknown name is
      // not sent to comics browse.
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('-tag:solo'),
          page: 1,
        ),
        'https://tailspace.com/browse',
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
      // Hot is surface-specific: comics Popularity, posts
      // Most liked. A single comics slug left merged Hot
      // posts in Recent order, matching Home's first screen.
      expect(tailspaceSearchQuery('order:rank').sort, 'hot');
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:rank'),
          page: 1,
        ),
        'https://tailspace.com/browse?sort=score-%28popularity%29',
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:rank'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts?sort=most-liked',
      );
      expect(
        tailspacePostsQueryParameters(
          query: tailspaceSearchQuery('order:rank'),
          page: 2,
        ),
        containsPair('sort', 'most-liked'),
      );
      // HAR 2026-12-10: comics Popularity is the same slug.
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:popularity'),
          page: 1,
        ),
        'https://tailspace.com/browse?sort=score-%28popularity%29',
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('rating:q order:trending'),
          page: 2,
        ),
        containsPair('sfwOnly', 'true'),
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:trending'),
          page: 1,
        ),
        'https://tailspace.com/browse?sort=trending',
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:trending'),
          page: 2,
        ),
        'https://tailspace.com/browse?page=2&sort=trending',
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('order:trending'),
          page: 1,
        ),
        containsPair('sort', 'trending'),
      );
      // HAR 2026-12-10: posts Trending is the same slug on
      // browse-posts (`browse-posts.data?sort=trending`).
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:trending'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts?sort=trending',
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:trending'),
          page: 2,
        ),
        'https://tailspace.com/browse-posts?page=2&sort=trending',
      );
      expect(
        tailspacePostsQueryParameters(
          query: tailspaceSearchQuery('order:trending'),
          page: 1,
        ),
        containsPair('sort', 'trending'),
      );
      // Comics-only sorts/categories never reach posts.
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('category:male order:quality'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts',
      );
      // HAR 2026-12-10: posts Most liked is
      // `browse-posts.data?sort=most-liked`, posts only.
      expect(tailspaceSearchQuery('order:most_liked').sort, 'most-liked');
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:most_liked'),
          page: 2,
        ),
        'https://tailspace.com/browse-posts?page=2&sort=most-liked',
      );
      expect(
        tailspacePostsQueryParameters(
          query: tailspaceSearchQuery('order:most_liked'),
          page: 1,
        ),
        containsPair('sort', 'most-liked'),
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:most_liked'),
          page: 1,
        ),
        'https://tailspace.com/browse',
      );
      // HAR 2026-12-10: posts rating is `rating=safe` /
      // `rating=explicit`, not comics' `sfwOnly=true`;
      // text search rides along (`search=dragon`).
      expect(tailspaceSearchQuery('rating:safe-ish').rating, 'q');
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('rating:q'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts?rating=safe',
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('dragon rating:e'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts?search=dragon&rating=explicit',
      );
      expect(
        tailspacePostsQueryParameters(
          query: tailspaceSearchQuery('rating:e'),
          page: 1,
        ),
        containsPair('rating', 'explicit'),
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('dragon'),
          page: 1,
        ),
        'https://tailspace.com/browse?search=dragon',
      );
      // HAR 2026-12-10: Updated is the default browse order
      // and sends no sort parameter.
      expect(tailspaceSearchQuery('order:updated').sort, isNull);
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:updated'),
          page: 1,
        ),
        'https://tailspace.com/browse',
      );
      // HAR 2026-12-10: posts Recent is likewise the
      // browse-posts default; page 2 sends only `page=2`.
      expect(tailspaceSearchQuery('order:recent').sort, isNull);
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:recent'),
          page: 2,
        ),
        'https://tailspace.com/browse-posts?page=2',
      );
      // The HAR named trending_27 actually captured Quality:
      // sort=average-score (quality).
      expect(
        tailspaceSearchQuery('order:quality').sort,
        'average-score (quality)',
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:quality'),
          page: 1,
        ),
        'https://tailspace.com/browse?sort=average-score+%28quality%29',
      );
      // HAR 2026-12-10: comics Your score is
      // `browse.data?sort=your-score`, comics only.
      expect(tailspaceSearchQuery('order:your_score').sort, 'your-score');
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:your-score'),
          page: 2,
        ),
        'https://tailspace.com/browse?page=2&sort=your-score',
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('order:your_score'),
          page: 1,
        ),
        containsPair('sort', 'your-score'),
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:your_score'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts',
      );
      // HAR 2026-12-10: comics Most pages is
      // `browse.data?sort=most-pages`, comics only.
      expect(tailspaceSearchQuery('order:most_pages').sort, 'most-pages');
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:most-pages'),
          page: 2,
        ),
        'https://tailspace.com/browse?page=2&sort=most-pages',
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('order:most_pages'),
          page: 1,
        ),
        containsPair('sort', 'most-pages'),
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:most_pages'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts',
      );
      // HAR 2026-12-10: comics Fewest pages is
      // `browse.data?sort=fewest-pages`, comics only.
      expect(tailspaceSearchQuery('order:fewest_pages').sort, 'fewest-pages');
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:fewest-pages'),
          page: 2,
        ),
        'https://tailspace.com/browse?page=2&sort=fewest-pages',
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('order:fewest_pages'),
          page: 1,
        ),
        containsPair('sort', 'fewest-pages'),
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:fewest_pages'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts',
      );
      // HAR 2026-12-10: comics Random is
      // `browse.data?sort=random`, comics only.
      expect(tailspaceSearchQuery('order:random').sort, 'random');
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('order:random'),
          page: 2,
        ),
        'https://tailspace.com/browse?page=2&sort=random',
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('order:random'),
          page: 1,
        ),
        containsPair('sort', 'random'),
      );
      // HAR 2026-12-10 page change: page 2 keeps the sort,
      // `browse.data?sort=random&page=2`.
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('order:random'),
          page: 2,
        ),
        {'page': 2, 'sort': 'random'},
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse-posts',
          query: tailspaceSearchQuery('order:random'),
          page: 1,
        ),
        'https://tailspace.com/browse-posts',
      );
      // HAR 2026-12-10: each comic category is `c=<Name>`;
      // selecting more sums them by repeating `c=` in
      // selection order (Mix, then Male, Female, Intersex).
      expect(tailspaceSearchQuery('category:male').categories, ['Male']);
      expect(tailspaceSearchQuery('category:female').categories, ['Female']);
      expect(tailspaceSearchQuery('category:intersex').categories, [
        'Intersex',
      ]);
      expect(tailspaceSearchQuery('category:mix').categories, ['Mix']);
      expect(tailspaceSearchQuery('category:all').categories, isEmpty);
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery(
            'category:mix category:male category:female '
            'category:intersex category:male',
          ),
          page: 1,
        ),
        'https://tailspace.com/browse?c=Mix&c=Male&c=Female&c=Intersex',
      );
      expect(
        tailspaceBrowseUrl(
          'https://tailspace.com/browse',
          query: tailspaceSearchQuery('category:male,female'),
          page: 2,
        ),
        'https://tailspace.com/browse?page=2&c=Male&c=Female',
      );
      expect(
        tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery('category:male category:mix'),
          page: 1,
        ),
        containsPair('c', ['Male', 'Mix']),
      );
      expect(
        () => tailspaceSearchQuery('category:unknown'),
        throwsA(isA<TailspaceException>()),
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
      // HAR 2026-12-10: own profile is `/user/<name>`
      // (data `/user/<name>.data`); it opens the in-app user.
      final TailspaceLink? profile = parseTailspaceLink(
        'https://tailspace.com/user/AliceArtist',
      );
      expect(profile?.kind, 'user');
      expect(profile?.username, 'AliceArtist');
      expect(profile?.url, 'https://tailspace.com/user/AliceArtist');
      final app_link.Link? profileLink = const app_link.TailspaceLinkParser()
          .parse('https://tailspace.com/user/AliceArtist');
      expect(profileLink?.type, app_link.LinkType.user);
      expect(profileLink?.id, 'AliceArtist');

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
    test('index keeps section order and dedupes comics/posts', () {
      final result = tailspaceHomePageFromHtml(
        '<h2>Featured</h2>${load('browse.html')}'
        '<h2>Recent posts</h2>'
        '<div><a href="/artist/Neo/post/4910">Requests</a>'
        '<span>Neo</span></div>'
        '<h2>Popular this week</h2>${load('browse.html')}',
      );
      expect(result.hasNextPage, isTrue);
      expect(result.posts.map((post) => post.id), [
        101,
        102,
        tailspacePostSyntheticId(4910),
      ]);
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
      // §120: detail sample is the full file, preview the
      // mini thumbnail; the viewer shows the sample.
      expect(post.file, 'https://pics.tailspace.com/post-media/abc.jpg');
      expect(post.sample, post.file);
      expect(
        post.preview,
        'https://pics.tailspace.com/post-media/abc-mini.jpg',
      );
      expect(isTailspacePartialPost(post), isFalse);
    });
    test('post detail prefers full file over related minis (§120)', () {
      // HAR tailspace-open-post: related `-mini` thumbs sit
      // beside the post's own full `<token>.jpg`.
      final post = tailspacePostDetailFromHtml(
        '<html><body><h1>Main</h1>'
        '<img src="https://pics.tailspace.com/post-media/rel-mini.jpg">'
        '<img src="https://pics.tailspace.com/post-media/main.jpg">'
        '</body></html>',
        artist: 'Jackaloo',
        postId: 4914,
      );
      expect(post.file, 'https://pics.tailspace.com/post-media/main.jpg');
      expect(post.sample, post.file);
      expect(
        post.preview,
        'https://pics.tailspace.com/post-media/main-mini.jpg',
      );
    });
    test('list post with date and mini sample stays partial (§120)', () {
      final page = tailspacePostsPageFromHtml(
        '<html><body><a href="/artist/Jackaloo/post/4915">'
        '<img src="https://pics.tailspace.com/post-media/abc-mini.jpg">'
        'Title <time datetime="2026-12-01T00:00:00Z"></time></a>'
        '</body></html>',
      );
      final post = page.posts.single;
      // Grid keeps the thumbnail…
      expect(post.sample, 'https://pics.tailspace.com/post-media/abc-mini.jpg');
      expect(post.file, 'https://pics.tailspace.com/post-media/abc.jpg');
      // …but opening it must read the detail, not reuse the
      // mini as if complete.
      expect(isTailspacePartialPost(post), isTrue);
    });
    test('post detail detects its collection as a pool', () {
      // Okami, 2026-12-11: the Gallery detail showed only
      // "tailspace post" and the artist, no Pools, for a post
      // in JedaySkayVoker's collection=13 ("My Little Pony ·
      // 3 of 568" on the site). Collections are pools too.
      final post = tailspacePostDetailFromHtml(
        '<html><body><h1>Night patrol</h1>'
        '<img src="https://pics.tailspace.com/post-media/abc-mini.jpg">'
        '<a href="/artist/JedaySkayVoker?tab=gallery&collection=13#work">'
        'My Little Pony 3 of 568</a>'
        '<a href="/artist/OtherArtist?tab=gallery&collection=99">'
        'Not mine 1 of 2</a>'
        '</body></html>',
        artist: 'JedaySkayVoker',
        postId: 4596,
      );
      final List<TailspaceCollectionPool> collections =
          tailspaceCollectionsForPost(post.id);
      expect(collections, hasLength(1));
      expect(collections.single.artist, 'JedaySkayVoker');
      expect(collections.single.collectionId, 13);
      expect(collections.single.title, 'My Little Pony');
      expect(collections.single.count, 568);
      expect(
        collections.single.url,
        'https://tailspace.com/artist/JedaySkayVoker'
        '?tab=gallery&collection=13',
      );
      // And it is listed among the detected pools for the
      // Pools page.
      expect(
        tailspaceDetectedCollectionPools().map((pool) => pool.poolKey),
        contains('tailspace-collection:JedaySkayVoker:13'),
      );
    });
    test('creator paginated JSON reads collection page 2+', () {
      // HAR tailspace-open-folder 2026-12-11: pages 2-13 of
      // collection=13, 45 posts a page, plain JSON.
      final page = tailspaceCreatorPostsFromPaginatedJson(
        '{"success":true,"error":null,"data":{"posts":['
        '{"id":1970,"postType":"general","title":"Pony",'
        '"description":"{\\"type\\":\\"doc\\",\\"content\\":[{\\"type\\":'
        '\\"paragraph\\",\\"content\\":[{\\"type\\":\\"text\\",'
        '\\"text\\":\\"Body\\"}]}]}","rating":"explicit",'
        '"releasedAt":"2026-11-02T19:00:00.000Z",'
        '"creator":{"username":"JedaySkayVoker"},'
        '"tags":[{"name":"pony"}],'
        '"media":[{"token":"tok123","fileType":"jpg",'
        '"mediaKind":"image","widthPx":1920,"heightPx":1080}],'
        '"likeCount":4,"commentCount":1,"yourLike":true,'
        '"collectionId":13}],"hasNextPage":true}}',
        artist: 'JedaySkayVoker',
        collectionId: 13,
      );
      expect(page, isNotNull);
      expect(page!.hasNextPage, isTrue);
      final post = page.posts.single;
      expect(post.id, tailspacePostSyntheticId(1970));
      expect(
        post.preview,
        'https://pics.tailspace.com/post-media/tok123-mini.jpg',
      );
      expect(post.file, 'https://pics.tailspace.com/post-media/tok123.jpg');
      expect(post.width, 1920);
      expect(post.rating, Rating.e);
      expect(post.isFavorited, isTrue);
      expect(post.description, contains('Body'));
      expect(isTailspacePartialPost(post), isTrue);
      expect(tailspaceCollectionsForPost(post.id).single.collectionId, 13);
      expect(
        tailspaceCreatorPostsFromPaginatedJson(
          '<html>log in</html>',
          artist: 'JedaySkayVoker',
        ),
        isNull,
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

    test('Home reads the index and Hot reads popularity', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/' ||
              options.uri.path == '/browse' ||
              options.uri.path == '/browse-posts',
          (options) => _html(
            options.uri.queryParameters['page'] == '2'
                ? load('browse.html').replaceAll('101', '103')
                : '<h2>Featured</h2>${load('browse.html')}',
          ),
        ),
      ]);
      final PostClient client = postClient(adapter);

      await client.page(query: {'tags': 'tailspace:home'});
      expect(adapter.requests.map((options) => options.uri.toString()), [
        'https://tailspace.com/',
      ]);
      // Home keeps scrolling: page 2 reads paginated browse,
      // deduped against the index page.
      adapter.requests.clear();
      final List<Post> homePage2 = await client.page(
        page: 2,
        query: {'tags': 'tailspace:home'},
      );
      expect(
        adapter.requests.map((options) => options.uri.path),
        containsAll(['/browse-posts', '/browse']),
      );
      expect(homePage2.map((post) => post.id), [103]);

      adapter.requests.clear();
      await client.page(query: {'tags': 'order:rank'});
      expect(adapter.requests.map((options) => options.uri.toString()), [
        'https://tailspace.com/browse-posts?sort=most-liked',
        'https://tailspace.com/browse?sort=score-%28popularity%29',
      ]);
    });

    test('Gallery pool parent query uses full jpg pages', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/c/'),
          (_) => _html(load('detail.html')),
        ),
      ]);
      final PostClient client = postClient(adapter);
      // Seed the parent exactly as a Gallery card/detail does,
      // then open the pool through parent:<comicId>.
      registerTailspaceComicUrl(
        7739,
        'https://tailspace.com/c/Till%20Tampering',
      );
      await client.get(id: 7739);
      final List<Post> pages = await client.page(
        query: {'tags': 'parent:7739'},
      );
      expect(pages, hasLength(2));
      expect(pages[1].preview, endsWith('/bbb222-mini.webp'));
      expect(pages[1].sample, endsWith('/bbb222.jpg'));
      expect(pages[1].file, endsWith('/bbb222.jpg'));
      expect(pages[1].sources.first, contains('#page-bbb222'));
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
      expect(post?.file, endsWith('/bbb222.jpg'));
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
      success: null,
    ));
    // HAR 2026-12-10 post like: liked reuses the success slot.
    expect(
      tailspaceLikeResult(
        '[{"_1":2},"data",{"_3":4,"_5":-5,"_1":6},"success",true,'
        '"error",{"_7":4,"_8":9},"liked","likeCount",1]',
      ),
      (liked: true, likeCount: 1, success: true),
    );
    // HAR 2026-12-10 post unlike: success stays true while
    // liked goes false and the count drops to 0.
    expect(
      tailspaceLikeResult(
        '[{"_1":2},"data",{"_3":4,"_5":-5,"_1":6},"success",true,'
        '"error",{"_7":8,"_9":10},"liked",false,"likeCount",0]',
      ),
      (liked: false, likeCount: 0, success: true),
    );
    // HAR 2026-12-10 comic save/unsave: success only, no
    // bookmarked state or count in the answer.
    expect(
      tailspaceLikeResult(
        '[{"_1":2},"data",{"_3":4,"_5":-5,"_1":-7},"success",true,'
        '"error"]',
      ),
      (liked: null, likeCount: null, success: true),
    );
  });

  test('gallery links and feed link split by surface', () {
    expect(
      tailspaceGalleryQueryFromLink('https://tailspace.com/'),
      'tailspace:home',
    );
    expect(
      tailspaceGalleryQueryFromLink(
        'https://tailspace.com/browse.data?search=dragon&sort=trending'
        '&c=Mix&c=Male&tag=8&excludeTag=9&sfwOnly=true'
        '&finishedOnly=true&page=2',
      ),
      'dragon tag:8 -tag:9 category:mix category:male '
      'rating:q finished:true order:trending',
    );
    expect(
      tailspaceGalleryQueryFromLink(
        'https://tailspace.com/browse-posts?search=dragon'
        '&rating=explicit&tag=suit&excludeTag=solo&sort=most-liked',
      ),
      'dragon tag:suit -tag:solo rating:e order:most_liked',
    );
    expect(
      tailspaceGalleryQueryFromLink(
        'https://tailspace.com/user/alice/liked/comics',
      ),
      'fav:alice',
    );
    expect(
      tailspaceGalleryQueryFromLink(
        'https://tailspace.com/artist/JedaySkayVoker'
        '?tab=gallery&collection=13',
      ),
      'user:JedaySkayVoker collection:13',
    );
    // Personal feed is Feeds, account blacklist never resolves.
    expect(
      tailspaceGalleryQueryFromLink('https://tailspace.com/browse-feed'),
      isNull,
    );
    expect(
      tailspaceGalleryQueryFromLink(
        'https://tailspace.com/me/account?section=tag-blacklisting',
      ),
      isNull,
    );
    expect(
      tailspaceFeedUrlFromInput('https://tailspace.com/browse-feed'),
      tailspaceFeedUrl,
    );
    expect(
      tailspaceGalleryOnlyLinkLabel('https://tailspace.com/browse'),
      'Tailspace comics browse',
    );
    expect(
      tailspaceGalleryOnlyLinkLabel('https://tailspace.com/rss/comics'),
      isNull,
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
  group('§336 follow, follows, feed grid', () {
    test('feed query kind and followed section', () {
      expect(
        tailspaceSearchQuery('tailspace:feed').kind,
        TailspaceQueryKind.feed,
      );
      final FollowedSection section = followedSectionForHost(
        'https://tailspace.com',
      );
      expect(section.kind, FollowedSectionKind.listing);
      expect(section.tags, 'tailspace:feed');
    });

    test('follows payload parses users, excludes self', () {
      final List<TailspaceFollow> follows = tailspaceFollowsFromData(
        '{"data":{"following":['
        '{"username":"artist_one","displayName":"Artist One",'
        '"userId":7,"profilePictureToken":"tok1"},'
        '{"username":"okamiarata","displayName":"Me","userId":1}'
        ']}}',
        exclude: 'okamiarata',
      );
      expect(follows, hasLength(1));
      expect(follows.single.displayName, 'Artist One');
      expect(follows.single.avatarUrl, contains('tok1'));
      expect(follows.single.userId, 7);
    });

    test('artist follow info reads id + flag', () {
      final info = tailspaceArtistFollowInfo(
        '{"creator":{"username":"Phluks","userId":112388},'
        '"isFollowing":true}',
        username: 'Phluks',
      );
      expect(info.userId, 112388);
      expect(info.following, isTrue);
    });

    test('feed posts become grid posts, comic update parent', () {
      final List<Post> posts = tailspaceFeedPostsFromData(
        '{"success":true,"data":{"hasNextPage":true,"posts":['
        '{"id":413,"postType":"general","title":"T",'
        '"rating":"explicit","releasedAt":"2026-11-04T16:51:56.000Z",'
        '"creator":{"userId":9,"username":"artist_one"},'
        '"tags":[{"id":1,"name":"red panda"}],'
        '"media":[{"token":"abc","fileType":"jpg","widthPx":100,'
        '"heightPx":120}],"likeCount":2,"yourLike":true},'
        '{"id":5,"postType":"comic-update","rating":"safe",'
        '"creator":{"username":"artist_two"},'
        '"comicUpdate":{"comicId":6388,"comicSlug":"My Comic",'
        '"pages":[{"token":"pg1","fileType":"jpg"}]}}'
        ']}}',
      );
      expect(posts, hasLength(2));
      expect(posts.first.uploaderName, 'artist_one');
      expect(posts.first.preview, contains('post-media/abc'));
      expect(posts.first.isFavorited, isTrue);
      expect(posts.last.id, 6388);
      expect(posts.last.preview, contains('comics/6388/pg1'));
      expect(posts.last.sources.single, contains('#page-pg1'));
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
