import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/contact.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:e1547/studio/data/fanbox_feed.dart';
import 'package:e1547/studio/data/pixiv_feed.dart';
import 'package:e1547/studio/widget/contact_networks.dart';
import 'package:e1547/topic/data/client.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Pixiv source tests: website ajax mapping and client behavior
/// against a fake Dio adapter. The real ajax path is Cloudflare-
/// challenged from datacenter IPs, so these fixtures pin the
/// shapes the adapter sends and parses; only a phone can prove
/// Pixiv answers them.
void main() {
  setUpAll(() async {
    initializeTestApp();
  });

  const String thumb =
      'https://i.pximg.net/c/250x250_80_a2/img-master/img/'
      '2026/01/02/03/04/05/123456789_p0_square1200.jpg';
  const String sample =
      'https://i.pximg.net/c/600x1200_90/img-master/img/'
      '2026/01/02/03/04/05/123456789_p0_master1200.jpg';

  Map<String, dynamic> listItem({
    int id = 123456789,
    int xRestrict = 1,
    int illustType = 0,
    int pageCount = 3,
    String createDate = '2026-01-02T03:04:05+09:00',
    bool bookmarked = true,
  }) => {
    'id': id,
    'title': 'Moonlit wolf',
    'description': 'A quiet night.',
    'url': thumb,
    'width': 1200,
    'height': 900,
    'illustType': illustType,
    'pageCount': pageCount,
    'userId': 4242,
    'userName': 'Artist',
    'tags': ['furry art', 'wolf', 'furry art'],
    'xRestrict': xRestrict,
    'createDate': createDate,
    'bookmarkData': bookmarked ? {'id': 987} : null,
  };

  Map<String, dynamic> detail({int illustType = 0, bool bookmarked = true}) => {
    'error': false,
    'message': '',
    'body': {
      'illustId': 123456789,
      'title': 'Moonlit wolf',
      'description': 'First line<br>Second <b>line</b>',
      'illustType': illustType,
      'pageCount': 3,
      'width': 1600,
      'height': 1200,
      'userId': 4242,
      'userName': 'Artist',
      'xRestrict': 2,
      'createDate': '2026-01-02T03:04:05+09:00',
      'likeCount': 44,
      'bookmarkCount': 55,
      'commentCount': 6,
      'bookmarkData': bookmarked ? {'id': 987} : null,
      'urls': {
        'original':
            'https://i.pximg.net/img-original/img/2026/01/02/'
            '123456789_p0.png',
        'regular': sample,
        'small': thumb,
      },
      'tags': {
        'tags': [
          {
            'tag': '狼',
            'translation': {'en': 'wolf'},
          },
          {'tag': 'furry art'},
        ],
      },
    },
  };

  List<Map<String, dynamic>> pages() => [
    for (int page = 0; page < 3; page++)
      {
        'width': 1600 - page,
        'height': 1200 - page,
        'urls': {
          'original':
              'https://i.pximg.net/img-original/img/2026/01/02/'
              '123456789_p$page.png',
          'regular':
              'https://i.pximg.net/c/600x1200_90/img-master/img/'
              '2026/01/02/123456789_p${page}_master1200.jpg',
          'small':
              'https://i.pximg.net/c/250x250_80_a2/img-master/img/'
              '2026/01/02/123456789_p${page}_square1200.jpg',
        },
      },
  ];

  Map<String, dynamic> novelBrief({int id = 26849016, int xRestrict = 0}) => {
    'id': '$id',
    'title': 'Gold I Bring to Crown You Anew',
    'description': 'And thus arrived the first king.',
    'url': 'https://i.pximg.net/c/600x600/novel-cover-master/img/cover.jpg',
    'tags': ['The Apothecary Diaries', 'Pairin'],
    'userId': '777',
    'userName': 'Nara Moore',
    'xRestrict': xRestrict,
    'wordCount': 968,
    'seriesId': '12345',
    'seriesTitle': 'Three Kings and a Princess',
    'createDate': '2025-12-29T14:59:00+09:00',
    'bookmarkData': null,
  };

  Map<String, dynamic> novelDetail({int xRestrict = 0}) => {
    'error': false,
    'message': '',
    'body': {
      'id': '26849016',
      'title': 'Gold I Bring to Crown You Anew',
      'description': 'And thus arrived the first king.',
      'content':
          '[chapter:Arrival]\n"Wake up, lazybones."\n\n'
          'Mao opened her eyes. [[rb:漢字 > kanji]] '
          '[[jumpuri:site > https://example.com]] [pixivimage:123]\n'
          '[newpage]\nSecond page &amp; more.',
      'coverUrl':
          'https://i.pximg.net/c/600x600/novel-cover-master/img/cover.jpg',
      'userId': '777',
      'userName': 'Nara Moore',
      'xRestrict': xRestrict,
      'wordCount': 968,
      'pageCount': 2,
      'createDate': '2025-12-29T14:59:00+09:00',
      'likeCount': 9,
      'bookmarkCount': 12,
      'commentCount': 6,
      'bookmarkData': null,
      'tags': {
        'tags': [
          {
            'tag': '薬屋のひとりごと',
            'translation': {'en': 'The Apothecary Diaries'},
          },
          {'tag': '白鈴'},
        ],
      },
      'seriesNavData': {
        'seriesId': 12345,
        'title': 'Three Kings and a Princess',
        'order': 2,
        'prev': {'id': '26849015', 'title': 'First', 'order': 1},
        'next': {'id': '26849017', 'title': 'Third', 'order': 3},
      },
    },
  };

  String nextDataHtml({
    String? pixivId,
    String? token,
    bool signupForm = false,
  }) {
    final Map<String, dynamic> state = {
      'userData': {
        'self': pixivId == null ? null : {'pixivId': pixivId},
      },
      'api': {'token': token},
    };
    final String payload = jsonEncode({
      'props': {
        'pageProps': {'serverSerializedPreloadedState': jsonEncode(state)},
      },
    });
    return '<html><body>'
        '${signupForm ? '<form id="signup-form"></form>' : ''}'
        '<script id="__NEXT_DATA__" type="application/json">'
        '$payload</script></body></html>';
  }

  group('mapping', () {
    test('list item maps sample, rating, tags, children, bookmark', () {
      final Post post = pixivPostFromListItem(listItem())!;
      expect(post.id, 123456789);
      expect(post.file, sample);
      expect(post.sample, sample);
      expect(post.preview, thumb);
      expect(post.rating, Rating.e);
      expect(post.tags['general'], ['furry_art', 'wolf']);
      expect(post.uploaderId, 4242);
      expect(post.uploaderName, 'Artist');
      expect(post.isFavorited, isTrue);
      expect(post.sources, ['https://www.pixiv.net/artworks/123456789']);
      expect(post.relationships.hasChildren, isTrue);
      expect(isPixivPartialPost(post), isTrue);
      expect(post.relationships.children, [
        pixivPagePostId(123456789, 1),
        pixivPagePostId(123456789, 2),
      ]);
      expect(pixivBookmarkState(listItem()).bookmarkId, 987);
      expect(
        pixivBookmarkState(listItem(bookmarked: false)).bookmarked,
        isFalse,
      );
    });

    test('xRestrict separates safe from R18 and R18G', () {
      expect(pixivRatingName(0), 's');
      expect(pixivRatingName(1), 'e');
      expect(pixivRatingName(2), 'e');
      expect(pixivPostFromListItem(listItem(xRestrict: 0))!.rating, Rating.s);
      expect(pixivPostFromListItem(listItem(xRestrict: 2))!.rating, Rating.e);
    });

    test('sample derivation handles square and custom thumbnails', () {
      expect(pixivSampleUrl(thumb), sample);
      expect(
        pixivSampleUrl(thumb.replaceAll('_square1200', '_custom1200')),
        sample,
      );
      // A custom cover serves from the `custom-thumb` path,
      // not `img-master` (HAR pixiv-user-bookmarks.har): the
      // sample must move to img-master too, or the URL 404s
      // — that broke manga thumbnails in Favorites and the
      // same broken sample in the detail (Okami 2026-12-11,
      // #153083792), while the Children pages still loaded.
      expect(
        pixivSampleUrl(
          'https://i.pximg.net/c/250x250_80_a2/custom-thumb/img/'
          '2026/01/02/03/04/05/123456789_p0_custom1200.jpg',
        ),
        sample,
      );
      expect(pixivSampleUrl('https://example.com/a.jpg'), contains('a.jpg'));
    });

    test('detail maps original, translated tags, counts, HTML text', () {
      final Post post = pixivPostFromDetail(detail())!;
      expect(post.file, contains('_p0.png'));
      expect(post.sample, sample);
      expect(post.rating, Rating.e);
      expect(post.tags['general'], ['狼', 'wolf', 'furry_art']);
      expect(post.score, 44);
      expect(post.favCount, 55);
      expect(post.commentCount, 6);
      expect(post.description, contains('First line\nSecond line'));
      expect(post.relationships.children, hasLength(2));
      expect(isPixivPartialPost(post), isFalse);
      expect(post.createdAt.year, greaterThan(2000));
    });

    test('detail page is a synthetic child with its own image', () {
      final Post post = pixivPostFromDetail(detail(), page: 2, pages: pages())!;
      expect(post.id, pixivPagePostId(123456789, 2));
      expect(post.file, contains('_p2.png'));
      expect(post.width, 1598);
      expect(post.relationships.parentId, 123456789);
      expect(post.relationships.children, isEmpty);
      expect(post.description, contains('Page 3 of 3.'));
      expect(post.sources, ['https://www.pixiv.net/artworks/123456789']);
    });

    test('ugoira is video by illustType and by Ugoira tag', () {
      final Post post = pixivPostFromDetail(detail(illustType: 2))!;
      expect(post.file, contains('_p0.png'));
      expect(post.ext, 'ugoira');
      expect(post.contentType, GalleryContentType.video);
      expect(post.type, PostType.image);
      final Post listed = pixivPostFromListItem(listItem(illustType: 2))!;
      expect(listed.ext, 'ugoira');
      expect(listed.contentType, GalleryContentType.video);
      expect(listed.rating, Rating.e);
      // Tag-only payload (no illustType): still video in grid.
      final Map<String, dynamic> tagged = listItem(illustType: 0);
      tagged['tags'] = ['Ugoira', 'wolf'];
      final Post byTag = pixivPostFromListItem(tagged)!;
      expect(byTag.ext, 'ugoira');
      expect(byTag.contentType, GalleryContentType.video);
      expect(postMediaKind(byTag), MediaKind.video);
    });

    test('ugoira meta + zip decode into ordered frames', () {
      final meta = pixivUgoiraMetaFromJson({
        'body': {
          'src': 'https://i.pximg.net/img-zip-ugoira/img/1_ugoira600x600.zip',
          'originalSrc': 'https://i.pximg.net/img-zip-ugoira/img/1.zip',
          'frames': [
            {'file': '000000.jpg', 'delay': 100},
            {'file': '000001.jpg', 'delay': 0},
            {'file': 'missing.jpg', 'delay': 50},
          ],
        },
      })!;
      expect(meta.src, contains('ugoira600x600'));
      final Archive archive = Archive()
        ..addFile(ArchiveFile.bytes('000001.jpg', [2, 2]))
        ..addFile(ArchiveFile.bytes('000000.jpg', [1]));
      final List<int> zip = ZipEncoder().encode(archive);
      final PixivUgoira ugoira = pixivUgoiraFromZip(zip, meta.frames)!;
      expect(ugoira.frames, hasLength(2));
      expect(ugoira.frames.first.bytes, [1]);
      expect(ugoira.frames.first.delay, const Duration(milliseconds: 100));
      // Malformed 0 delay is clamped, never a spin.
      expect(ugoira.frames.last.delay, const Duration(milliseconds: 10));
      expect(pixivUgoiraMetaFromJson({'body': {}}), isNull);
      expect(pixivUgoiraFromZip([1, 2, 3], meta.frames), isNull);
    });

    test('search, works, bookmarks and ranking pages map', () {
      expect(
        pixivPostsFromSearch({
          'body': {
            'illustManga': {
              'data': [
                listItem(id: 1),
                {'title': 'broken'},
              ],
            },
          },
        }).single.id,
        1,
      );
      expect(
        pixivPostsFromWorks({
          'body': {
            'works': {'2': listItem(id: 2), '5': listItem(id: 5), '9': null},
          },
        }).map((post) => post.id),
        [5, 2],
      );
      expect(
        pixivPostsFromBookmarks({
          'body': {
            'works': [listItem(id: 7)],
          },
        }).single.id,
        7,
      );
      final Post ranked = pixivPostsFromRanking({
        'contents': [
          {
            'illust_id': 8,
            'title': 'Ranked',
            'url': thumb,
            'width': 800,
            'height': 600,
            'illust_page_count': 2,
            'user_id': 4242,
            'user_name': 'Artist',
          },
        ],
      }).single;
      expect(ranked.rating, Rating.s);
      expect(ranked.sample, sample);
      expect(ranked.relationships.children, [pixivPagePostId(8, 1)]);
    });

    test('user profile and search keep numeric id as name', () {
      final User user = pixivUserFromProfile({
        'body': {
          'userId': 4242,
          'name': 'Artist Name',
          'imageBig': 'https://i.pximg.net/user-profile/img/avatar.jpg',
          'comment': 'Hello',
        },
      })!;
      expect(user.id, 4242);
      expect(user.name, '4242');
      expect(user.stats?.levelString, 'Artist Name');
      expect(user.avatarUrl, contains('i.pximg.net'));
      final PartialUser partial = pixivPartialUserFromSearch({
        'userId': 4242,
        'profileImageUrl': 'https://i.pximg.net/avatar.jpg',
      })!;
      expect(partial.name, '4242');
    });
  });

  test('novel brief and detail map as Reading with cover and body', () {
    final Post brief = pixivNovelFromListItem(novelBrief())!;
    expect(brief.id, pixivNovelPostId(26849016));
    expect(brief.ext, 'txt');
    expect(brief.file, isNull);
    expect(brief.preview, contains('novel-cover'));
    expect(brief.rating, Rating.s);
    expect(brief.uploaderId, 777);
    expect(brief.uploaderName, 'Nara Moore');
    expect(brief.description, contains('Three Kings and a Princess'));
    expect(brief.description, contains('968 word(s)'));
    expect(brief.sources, ['https://www.pixiv.net/novel/show.php?id=26849016']);
    expect(brief.pools, isNull);

    final Post detailPost = pixivNovelFromDetail(novelDetail())!;
    expect(detailPost.ext, 'txt');
    expect(detailPost.pools, isEmpty);
    expect(detailPost.tags['general'], contains('The_Apothecary_Diaries'));
    expect(detailPost.description, contains('#2'));
    expect(detailPost.description, contains('Arrival'));
    expect(detailPost.description, contains('Wake up, lazybones.'));
    expect(detailPost.description, contains('漢字'));
    expect(detailPost.description, contains('site (https://example.com)'));
    expect(detailPost.description, contains('Second page & more.'));
    expect(detailPost.description, isNot(contains('[chapter:')));
    expect(detailPost.description, isNot(contains('[newpage]')));
    expect(detailPost.description, contains('Previous: First'));
    expect(detailPost.description, contains('id=26849017'));
    expect(pixivNovelFromDetail(novelDetail(xRestrict: 1))!.rating, Rating.e);
    expect(
      pixivNovelsFromSearch({
        'body': {
          'novel': {
            'data': [novelBrief()],
          },
        },
      }).single.ext,
      'txt',
    );
    expect(
      pixivNovelsFromDiscovery({
        'body': {
          'novels': [novelBrief()],
        },
      }).single.id,
      pixivNovelPostId(26849016),
    );
  });

  group('query translation', () {
    test('empty is home, order:rank is ranking', () {
      expect(pixivSearchQuery('').kind, PixivQueryKind.home);
      expect(pixivSearchQuery('order:rank').kind, PixivQueryKind.ranking);
    });

    test('words, rating, order, negation and metatags translate', () {
      final PixivSearchQuery query = pixivSearchQuery(
        'furry_art -dog ~wolf rating:e order:score unknown:value',
      );
      expect(query.kind, PixivQueryKind.search);
      expect(query.word, 'furry art -dog wolf');
      expect(query.mode, 'r18');
      expect(query.order, 'popular_d');
      expect(pixivSearchQuery('wolf rating:s').mode, 'safe');
      expect(pixivSearchQuery('wolf -rating:e').mode, 'safe');
      expect(pixivSearchQuery('wolf order:id').order, 'date');
    });

    test('author, bookmarks, artwork and pages are distinct', () {
      expect(pixivSearchQuery('user:4242').kind, PixivQueryKind.author);
      expect(pixivSearchQuery('uploader:4242').userId, 4242);
      expect(pixivSearchQuery('fav:4242').kind, PixivQueryKind.bookmarks);
      expect(pixivSearchQuery('id:123').illustId, 123);
      expect(pixivSearchQuery('parent:123').kind, PixivQueryKind.pages);
      final PixivSearchQuery named = pixivSearchQuery('artist:Some_Name');
      expect(named.kind, PixivQueryKind.search);
      expect(named.word, 'Some Name');
    });

    test('type:reading selects novels for search, author, discovery', () {
      final PixivSearchQuery search = pixivSearchQuery(
        'wolf type:reading rating:s',
      );
      expect(search.kind, PixivQueryKind.novels);
      expect(search.word, 'wolf');
      expect(search.mode, 'safe');
      expect(pixivSearchQuery('type:reading').kind, PixivQueryKind.novels);
      final PixivSearchQuery author = pixivSearchQuery('user:777 type:reading');
      expect(author.kind, PixivQueryKind.novels);
      expect(author.userId, 777);
      expect(author.novelBookmarks, isFalse);
      final PixivSearchQuery fav = pixivSearchQuery('fav:777 type:reading');
      expect(fav.novelBookmarks, isTrue);
      expect(pixivSearchQuery('wolf type:image').kind, PixivQueryKind.search);
    });

    test('type:video selects ugoira search, ranking, author', () {
      final PixivSearchQuery search = pixivSearchQuery('furry type:video');
      expect(search.kind, PixivQueryKind.search);
      expect(search.word, 'furry');
      expect(search.ugoira, isTrue);
      final PixivSearchQuery empty = pixivSearchQuery('type:video');
      expect(empty.kind, PixivQueryKind.home);
      expect(empty.ugoira, isTrue);
      expect(pixivSearchQuery('user:777 type:ugoira').ugoira, isTrue);
      expect(pixivSearchQuery('fav:777 type:video').ugoira, isTrue);
      expect(pixivSearchQuery('furry').ugoira, isFalse);
    });

    test('mobile r18 categories and tabs translate', () {
      // Illustrations / Manga share the Image chip; Ugoira is
      // Video and Novels Reading — no new Gallery category.
      expect(pixivSearchQuery('type:image').workType, 'illust');
      expect(pixivSearchQuery('wolf type:manga').workType, 'manga');
      expect(pixivSearchQuery('user:777 type:manga').workType, 'manga');
      expect(pixivSearchQuery('fav:777 type:image').workType, 'illust');
      expect(pixivSearchQuery('pixiv:r18-new').r18Section, 'new');
      expect(pixivSearchQuery('pixiv:r18-following').r18Section, 'following');
      final PixivSearchQuery rankings = pixivSearchQuery(
        'pixiv:r18-rankings type:manga',
      );
      expect(rankings.r18Section, 'rankings');
      expect(rankings.r18Ranking, isTrue);
      expect(rankings.workType, 'manga');
    });

    test('popular r18 link and query stay NSFW-gated', () {
      final PixivLink? parsed = parsePixivLink(
        'https://www.pixiv.net/popular.php?mode=r18',
      );
      expect(parsed?.kind, 'popular-r18');
      expect(parsed?.url, 'https://www.pixiv.net/popular.php?mode=r18');
      final PixivSearchQuery query = pixivSearchQuery(
        'order:rank pixiv:popular-r18',
      );
      expect(query.kind, PixivQueryKind.ranking);
      expect(query.r18Ranking, isTrue);
      expect(pixivSearchQuery('order:rank').r18Ranking, isFalse);
    });

    test('newest by users is everyone, newest followed is its own section', () {
      // HAR pixiv-newest-by-users*.har: /new_illust.php,
      // /ajax/illust/new + /ajax/novel/new, r18 flag.
      final PixivLink? parsed = parsePixivLink(
        'https://www.pixiv.net/new_illust.php',
      );
      expect(parsed?.kind, 'newest-by-users');
      final PixivSearchQuery query = pixivSearchQuery(
        'pixiv:newest-by-users type:manga',
      );
      expect(query.kind, PixivQueryKind.newestByUsers);
      expect(query.workType, 'manga');
      expect(query.mode, 'all');
      expect(
        pixivSearchQuery('pixiv:newest-by-users', r18Only: true).mode,
        'r18',
      );
      final PixivSearchQuery novels = pixivSearchQuery(
        'pixiv:newest-by-users type:reading',
      );
      expect(novels.kind, PixivQueryKind.novels);
      expect(novels.newestByUsers, isTrue);
      // Newest followed is its own section (/following,
      // /ajax/follow_latest) — not Home (Discovery).
      expect(
        parsePixivLink('https://www.pixiv.net/following')?.kind,
        'newest-followed',
      );
      expect(
        pixivSearchQuery('pixiv:newest-followed').kind,
        PixivQueryKind.newestFollowed,
      );
      expect(pixivSearchQuery('pixiv:newest-followed').newestFollowed, isTrue);
      expect(
        pixivSearchQuery('pixiv:newest-followed type:manga').kind,
        PixivQueryKind.newestFollowed,
      );
      expect(
        pixivSearchQuery('pixiv:newest-followed type:reading').kind,
        PixivQueryKind.novels,
      );
      expect(
        pixivSearchQuery('pixiv:newest-followed type:reading').newestFollowed,
        isTrue,
      );
      // Followed has the site's three modes (Okami 2026-12-11):
      // /following combined, ?mode=safe, ?mode=r18. The ajax
      // takes the same `mode`: NSFW on leaves `all`
      // (combined); NSFW off appends `rating:s` (safe) — the
      // transform _searchPixiv applies; the R-18 source
      // forces `r18`.
      expect(pixivSearchQuery('pixiv:newest-followed').mode, 'all');
      expect(
        pixivSearchQuery(danbooruSafeOnlyTags('pixiv:newest-followed')).mode,
        'safe',
      );
      expect(
        pixivSearchQuery('pixiv:newest-followed', r18Only: true).mode,
        'r18',
      );
      // Home is Discovery, even with a category chip: no
      // top-feed branch, signed-in or guest.
      expect(pixivSearchQuery('').kind, PixivQueryKind.home);
      expect(pixivSearchQuery('type:manga').kind, PixivQueryKind.home);
      expect(pixivSearchQuery('type:manga').workType, 'manga');
      expect(pixivSearchQuery('type:image').kind, PixivQueryKind.home);
      expect(pixivSearchQuery('', r18Only: true).kind, PixivQueryKind.home);
      expect(pixivSearchQuery('', r18Only: true).mode, 'r18');
      expect(pixivSearchQuery('', r18Only: true).r18Ranking, isFalse);
      expect(
        pixivPostsFromNewest({
          'body': {
            'illusts': [listItem(id: 5)],
            'lastId': '5',
          },
        }).single.id,
        5,
      );
      // Profile Show more -> gallery by section.
      expect(
        parsePixivLink(
          'https://www.pixiv.net/en/users/83704360/artworks',
        )?.kind,
        'user-artworks',
      );
      expect(
        parsePixivLink('https://www.pixiv.net/users/83704360/manga')?.kind,
        'user-manga',
      );
      expect(
        parsePixivLink('https://www.pixiv.net/users/83704360/novels')?.kind,
        'user-novels',
      );
      expect(
        pixivNewestLastId({
          'body': {'lastId': '123'},
        }),
        '123',
      );
    });

    test('r18 only source forces r18 search, novels and ranking', () {
      expect(isPixivR18Host(pixivR18Host), isTrue);
      expect(isPixivR18Host('https://www.pixiv.net'), isFalse);
      expect(pixivSearchQuery('wolf', r18Only: true).mode, 'r18');
      expect(pixivSearchQuery('wolf rating:s', r18Only: true).mode, 'r18');
      expect(pixivSearchQuery('wolf type:reading', r18Only: true).mode, 'r18');
      // R-18 Home is Discovery r18, not Popular/ranking;
      // Hot (order:rank) in the R-18 source is still r18.
      expect(pixivSearchQuery('', r18Only: true).kind, PixivQueryKind.home);
      expect(pixivSearchQuery('', r18Only: true).mode, 'r18');
      expect(pixivSearchQuery('', r18Only: true).r18Ranking, isFalse);
      expect(
        pixivSearchQuery('order:rank', r18Only: true).kind,
        PixivQueryKind.ranking,
      );
      expect(pixivSearchQuery('order:rank', r18Only: true).r18Ranking, isTrue);
    });

    test('synthetic page ids round-trip only above the threshold', () {
      expect(pixivPagePostId(123456789, 0), 123456789);
      expect(pixivDecodePagePostId(123456789), isNull);
      expect(pixivDecodePagePostId(pixivPagePostId(123456789, 2)), (
        illustId: 123456789,
        page: 2,
      ));
      expect(pixivDecodeNovelPostId(pixivNovelPostId(26849016)), 26849016);
      expect(pixivDecodeNovelPostId(123456789), isNull);
    });
  });

  group('session and capture proof', () {
    const Map<String, String> signedHeaders = {
      'Cookie': 'PHPSESSID=4242_secret; other=value',
    };

    test('stored PHPSESSID yields session and numeric user id', () {
      expect(hasPixivSession(signedHeaders), isTrue);
      expect(pixivUserIdFromSession(signedHeaders), 4242);
      expect(hasPixivSession(const {'cookie': 'PHPSESSID=guest'}), isFalse);
      expect(
        pixivUserIdFromSession(const {'Cookie': 'PHPSESSID=guest'}),
        isNull,
      );
      expect(hasPixivSession(null), isFalse);
    });

    test('auto-save requires cookie plus signed-in page proof', () {
      final String signed = nextDataHtml(pixivId: '4242', token: 'csrf');
      final String guest = nextDataHtml(signupForm: true);
      expect(pixivLoggedInUserId(signed), '4242');
      expect(pixivCsrfToken(signed), 'csrf');
      expect(
        pixivCaptureProof(
          presentCookieNames: const ['PHPSESSID'],
          pageHtml: signed,
        ),
        isTrue,
      );
      expect(
        pixivCaptureProof(
          presentCookieNames: const ['PHPSESSID'],
          pageHtml: guest,
        ),
        isFalse,
      );
      expect(
        pixivCaptureProof(presentCookieNames: const [], pageHtml: signed),
        isFalse,
      );
      expect(
        pixivCaptureProof(
          presentCookieNames: const ['PHPSESSID'],
          pageHtml: nextDataHtml(pixivId: '4242', signupForm: true),
        ),
        isFalse,
      );
    });

    test('challenge HTML is recognized', () {
      expect(isPixivChallengeHtml('<title>Just a moment...</title>'), isTrue);
      expect(isPixivChallengeHtml('challenge-platform'), isTrue);
      expect(isPixivChallengeHtml('<html>Pixiv</html>'), isFalse);
    });
  });

  group('links, contacts and media headers', () {
    test('artwork and user links parse with locale prefixes', () {
      expect(
        parsePixivLink('https://www.pixiv.net/en/artworks/123?x=1')?.url,
        'https://www.pixiv.net/artworks/123',
      );
      expect(parsePixivLink('https://pixiv.net/users/4242')?.kind, 'user');
      final PixivLink? novelLink = parsePixivLink(
        'https://www.pixiv.net/novel/show.php?id=26849016',
      );
      expect(novelLink?.kind, 'novel');
      expect(
        novelLink?.url,
        'https://www.pixiv.net/novel/show.php?id=26849016',
      );
      expect(
        parsePixivLink('https://www.pixiv.net/en/novel/26849016')?.kind,
        'novel',
      );
      expect(
        parsePixivLink('https://www.pixiv.net/novel/series/12345'),
        isNull,
      );
      final Link? novelPostLink = const PixivLinkParser().parse(
        'https://www.pixiv.net/novel/show.php?id=26849016',
      );
      expect(novelPostLink?.type, LinkType.post);
      expect(novelPostLink?.id, pixivNovelPostId(26849016));
      expect(
        manualPublishedUrl(
          host: 'pixiv.net',
          postId: pixivNovelPostId(26849016),
        ),
        'https://www.pixiv.net/novel/show.php?id=26849016',
      );
      expect(parsePixivLink('https://example.com/artworks/123'), isNull);
      final Link? postLink = const PixivLinkParser().parse(
        'https://www.pixiv.net/artworks/123',
      );
      expect(postLink?.type, LinkType.post);
      expect(postLink?.id, 123);
      expect(postLink?.host, 'https://www.pixiv.net');
      final Link? userLink = const PixivLinkParser().parse(
        'https://www.pixiv.net/users/4242',
      );
      expect(userLink?.type, LinkType.user);
      expect(userLink?.id, 4242);
    });

    test('studio links reuse Pixiv artwork and author searches', () {
      expect(uploaderSearchTag('https://www.pixiv.net', '4242'), 'user:4242');
      final published = parsePublishedPostUrl(
        'https://www.pixiv.net/en/artworks/123456789',
      );
      expect(published?.host, 'pixiv.net');
      expect(published?.postId, 123456789);
      expect(
        manualPublishedUrl(
          host: 'pixiv.net',
          postId: pixivPagePostId(123456789, 2),
        ),
        'https://www.pixiv.net/artworks/123456789',
      );
      final Post child = pixivPostFromDetail(
        detail(),
        page: 2,
        pages: pages(),
      )!;
      expect(
        postPageUrl(post: child, host: 'https://www.pixiv.net'),
        'https://www.pixiv.net/artworks/123456789',
      );
    });

    test('contact Pixiv profile and artist page require numeric id', () {
      expect(suggestedSocialNetworks, contains('Pixiv'));
      expect(
        const ContactMethodEntry(
          type: ContactMethod.social,
          network: 'Pixiv',
          value: '4242',
        ).profileUrl,
        'https://www.pixiv.net/users/4242',
      );
      expect(
        const ContactMethodEntry(
          type: ContactMethod.social,
          network: 'Pixiv',
          value: 'Artist Name',
        ).profileUrl,
        isNull,
      );
      final target = artistPageGalleryTarget(
        'https://www.pixiv.net/en/users/4242',
      );
      expect(target?.host, 'pixiv.net');
      expect(target?.artist, '4242');
      expect(target?.searchTags, 'user:4242');
    });

    test('pximg media carries the Pixiv Referer', () {
      expect(mediaHttpHeaders(thumb), {'Referer': 'https://www.pixiv.net/'});
      expect(
        mediaHttpHeaders('https://s.pximg.net/avatar.jpg')?['Referer'],
        'https://www.pixiv.net/',
      );
      expect(mediaHttpHeaders('https://example.com/a.jpg'), isNull);
    });
  });

  group('preset and status', () {
    Identity identity({String? username, Map<String, String>? headers}) =>
        Identity(
          id: 1,
          host: 'https://www.pixiv.net',
          username: username,
          headers: headers,
        );

    test('preset exists and both modes have honest local status', () {
      expect(sourcePresets.map((preset) => preset.name), contains('Pixiv'));
      expect(
        sourcePresets.map((preset) => preset.name),
        contains('Pixiv R-18'),
      );
      expect(sourcePresetForHost(pixivR18Host)?.name, 'Pixiv R-18');
      expect(sourcePresetForHost('https://www.pixiv.net')?.name, 'Pixiv');
      expect(isPixivHost('https://www.pixiv.net'), isTrue);
      expect(identityStatus(identity()), IdentityStatus.ok);
      expect(
        identityStatus(identity(username: '4242')),
        IdentityStatus.warning,
      );
      expect(
        identityStatus(
          identity(
            username: '4242',
            headers: const {'Cookie': 'PHPSESSID=4242_secret'},
          ),
        ),
        IdentityStatus.ok,
      );
      expect(
        identityStatusWithAvailability(
          identity(
            username: '4242',
            headers: const {'Cookie': 'PHPSESSID=4242_secret'},
          ),
          pixivAvailable: false,
        ),
        IdentityStatus.warning,
      );
    });
  });

  group('shared session between Pixiv variants', () {
    test('adding r18 inherits session; reconnect syncs both', () async {
      final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
      addTearDown(sqlite.close);
      final IdentityRepository repo = IdentityRepository(sqlite);
      final Identity general = await repo.add(
        const IdentityRequest(
          host: 'https://www.pixiv.net',
          username: '4242',
          headers: {'Cookie': 'PHPSESSID=4242_secret'},
        ),
      );
      final Identity r18 = await repo.add(
        const IdentityRequest(host: pixivR18Host),
      );
      expect(r18.username, '4242');
      expect(hasPixivSession(r18.headers), isTrue);
      // General identity row untouched by adding the variant.
      expect((await repo.get(general.id)).host, 'https://www.pixiv.net');
      await repo.replace(
        r18.copyWith(headers: const {'Cookie': 'PHPSESSID=4242_new'}),
      );
      expect(
        pixivSessionCookie((await repo.get(general.id)).headers),
        '4242_new',
      );
    });

    test('block denylist is shared general <-> r18, unblock too', () async {
      // Okami 2026-12-12: blocking a Pixiv user did not hide
      // their works, in general or in R-18. The denylist is
      // local (never pushed to the Pixiv account) and one
      // list for both variants.
      final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
      addTearDown(sqlite.close);
      final IdentityRepository identities = IdentityRepository(sqlite);
      final TraitsRepository traits = TraitsRepository(sqlite);
      // A second Pixiv account must not inherit the blocks.
      // Created first: adding a Pixiv identity inherits the
      // family session/user id, so creating it after the
      // signed-in general identity would merge the two.
      final Identity other = await identities.add(
        const IdentityRequest(host: 'https://www.pixiv.net', username: '777'),
      );
      final Identity general = await identities.add(
        const IdentityRequest(
          host: 'https://www.pixiv.net',
          username: '4242',
          headers: {'Cookie': 'PHPSESSID=4242_secret'},
        ),
      );
      final Identity r18 = await identities.add(
        const IdentityRequest(host: pixivR18Host),
      );
      // The seeded database may already carry a traits row
      // for the first identity.
      for (final Identity identity in [general, r18, other]) {
        if (await traits.getOrNull(identity.id) == null) {
          await traits.add(TraitsRequest(identity: identity.id));
        }
      }

      // Block saved in general (legacy bare-id form included)
      // reaches R-18, not the other account.
      final Traits generalTraits = await traits.get(general.id);
      await traits.replace(
        generalTraits.copyWith(denylist: ['user:!999', 'user:888']),
      );
      expect((await traits.get(r18.id)).denylist, ['user:!999', 'user:888']);
      expect((await traits.get(other.id)).denylist, isEmpty);

      // Unblock in R-18 propagates back to general.
      final Traits r18Traits = await traits.get(r18.id);
      await traits.replace(r18Traits.copyWith(denylist: ['user:!999']));
      expect((await traits.get(general.id)).denylist, ['user:!999']);

      // A pair desynced before mirroring heals by union on
      // sync (activation), without touching the other account.
      final Traits desynced = await traits.get(general.id);
      await sqlite.customStatement(
        'UPDATE traits_table SET denylist = ? WHERE id = ?',
        ['["user:!555"]', r18.id],
      );
      expect(desynced.denylist, ['user:!999']);
      final Traits? healed = await traits.syncPixivDenylist(general.id);
      expect(healed?.denylist, ['user:!999', 'user:!555']);
      expect((await traits.get(r18.id)).denylist, ['user:!999', 'user:!555']);
      expect((await traits.get(other.id)).denylist, isEmpty);

      // White socks (Okami's Pixiv denylist, 2026-12-12) is
      // not a minor signal by itself: a bare 白袜 entry is
      // re-scoped to non-safe ratings on sync so safe works
      // keep showing, in both variants. Deleting the entry
      // removes it for good — sync never re-seeds it.
      await sqlite.customStatement(
        'UPDATE traits_table SET denylist = ? WHERE id = ?',
        ['["user:!999", "白袜"]', general.id],
      );
      final Traits? rescoped = await traits.syncPixivDenylist(general.id);
      expect(rescoped?.denylist, [
        'user:!999',
        pixivWhiteSocksDenylistEntry,
        'user:!555',
      ]);
      expect((await traits.get(r18.id)).denylist, [
        'user:!999',
        pixivWhiteSocksDenylistEntry,
        'user:!555',
      ]);
      final Traits withoutSocks = await traits.get(general.id);
      await traits.replace(
        withoutSocks.copyWith(denylist: ['user:!999', 'user:!555']),
      );
      final Traits? afterDelete = await traits.syncPixivDenylist(general.id);
      expect(afterDelete?.denylist, ['user:!999', 'user:!555']);

      // A new Pixiv identity starts with the editable
      // scoped entry; other hosts do not.
      expect(
        ClientFactory()
            .createDefaultTraits(
              const Identity(
                id: 9,
                host: 'https://www.pixiv.net',
                username: null,
                headers: null,
              ),
            )
            .denylist,
        [pixivWhiteSocksDenylistEntry],
      );
      expect(
        ClientFactory()
            .createDefaultTraits(
              const Identity(
                id: 9,
                host: pixivR18Host,
                username: null,
                headers: null,
              ),
            )
            .denylist,
        [pixivWhiteSocksDenylistEntry],
      );
    });

    test('legacy r18 posts carry their author for Block', () {
      // HAR shape: author link inside the same <li> block.
      final List<Post> posts = pixivPostsFromLegacyHtml(
        '<ul><li id="il123"><article><div class="imgbox">'
        '<a href="/en/artworks/123456789"><img src="$thumb"></a></div>'
        '<div class="works-info"><div class="author"><span>by </span>'
        '<a class="author" href="/en/users/4242">Artist</a></div></div>'
        '</article></li></ul>',
      );
      expect(posts.single.uploaderId, 4242);
      expect(posts.single.uploaderName, 'Artist');
      expect(posts.single.isDeniedBy(['user:!4242']), isTrue);
      expect(posts.single.isDeniedBy(['user:4242']), isTrue);

      final List<Post> novels = pixivNovelsFromLegacyHtml(
        '<ul><li><article><div class="works-info">'
        '<a href="/novel/show.php?id=987654">cover</a></div>'
        '<h3><a href="/en/users/4242" class="author">Artist</a></h3>'
        '</article></li></ul>',
      );
      expect(novels.single.uploaderId, 4242);
      expect(novels.single.isDeniedBy(['user:!4242']), isTrue);
    });
  });

  group('post and user clients', () {
    PostClient postClient(
      _FakeAdapter adapter, {
      bool signedIn = false,
      bool usernameWithoutSession = false,
      bool r18 = false,
    }) {
      final Dio dio = _dio(adapter);
      final Identity identity = Identity(
        id: 1,
        host: r18 ? pixivR18Host : 'https://www.pixiv.net',
        username: signedIn || usernameWithoutSession ? '4242' : null,
        headers: signedIn ? const {'Cookie': 'PHPSESSID=4242_secret'} : null,
      );
      return PostClient(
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
    }

    UserClient userClient(
      _FakeAdapter adapter, {
      String? username,
      bool signedIn = false,
    }) {
      final Dio dio = _dio(adapter);
      return UserClient(
        dio: dio,
        identity: Identity(
          id: 1,
          host: 'https://www.pixiv.net',
          username: username,
          headers: signedIn
              ? const {'Cookie': 'PHPSESSID=24986771_secret'}
              : null,
        ),
      );
    }

    test('guest search sends ajax parameters and Referer', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/ajax/search/artworks/'),
          (_) => _json({
            'error': false,
            'body': {
              'illustManga': {
                'data': [listItem()],
              },
            },
          }),
        ),
      ]);
      final List<Post> posts = await postClient(
        adapter,
      ).page(page: 2, query: {'tags': 'furry_art rating:s order:score'});
      expect(posts.single.id, 123456789);
      final RequestOptions request = adapter.requests.single;
      expect(request.uri.queryParameters['word'], 'furry art');
      expect(request.uri.queryParameters['mode'], 'safe');
      expect(request.uri.queryParameters['order'], 'popular_d');
      expect(request.uri.queryParameters['p'], '2');
      expect(
        request.headers['Referer'],
        'https://www.pixiv.net/tags/furry%20art',
      );
    });

    test('§660 guest home challenged discovery serves ranking', () async {
      // Desktop Anonymous (Okami 2026-12-17): Discovery
      // bot-check must not end Home in "Failed to load
      // posts"; public daily ranking is the guest fallback.
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/discovery/artworks',
          (_) => _html('Just a moment...', status: 403),
        ),
        (
          (options) => options.uri.path == '/ranking.php',
          (_) => _json({
            'contents': [
              {
                'illust_id': 555,
                'title': 'Guest ranking',
                'url': thumb,
                'width': 1200,
                'height': 900,
                'illust_type': 0,
                'illust_page_count': 1,
                'user_id': 4242,
                'user_name': 'Artist',
              },
            ],
          }),
        ),
      ]);
      final List<Post> posts = await postClient(adapter).page();
      expect(posts.single.id, 555);
      expect(adapter.requests.map((r) => r.uri.path), [
        '/ajax/discovery/artworks',
        '/ranking.php',
      ]);
      expect(
        adapter.requests.first.headers['Referer'],
        'https://www.pixiv.net/discovery',
      );
      expect(
        adapter.requests.last.headers['Referer'],
        'https://www.pixiv.net/ranking.php',
      );
      expect(pixivChallengeHelp, contains('not login-forced'));
    });

    test('ranking response without error field is accepted', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ranking.php',
          (_) => _json({
            'contents': [
              {
                'illust_id': 8,
                'title': 'Ranked',
                'url': thumb,
                'width': 800,
                'height': 600,
                'illust_page_count': 1,
                'user_id': 4242,
                'user_name': 'Artist',
              },
            ],
          }),
        ),
      ]);
      final List<Post> posts = await postClient(
        adapter,
      ).page(query: {'tags': 'order:rank'});
      expect(posts.single.id, 8);
      expect(adapter.requests.single.uri.queryParameters['p'], '1');
      // The general ranking is not a mobile-only page.
      expect(
        adapter.requests.single.headers['User-Agent'],
        isNot(pixivMobileUserAgent),
      );
    });

    test('video chip searches ugoira only and ranks ugoira', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/ajax/search/artworks/'),
          (_) => _json({
            'error': false,
            'body': {
              'illustManga': {
                'data': [listItem(illustType: 2)],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ranking.php',
          (_) => _json({
            'contents': [
              {
                'illust_id': 8,
                'title': 'Animated',
                'url': thumb,
                'width': 800,
                'height': 600,
                'illust_page_count': 1,
                'user_id': 4242,
                'user_name': 'Artist',
              },
            ],
          }),
        ),
      ]);
      final PostClient client = postClient(adapter);
      final List<Post> found = await client.page(
        query: {'tags': 'furry type:video'},
      );
      expect(found.single.ext, 'ugoira');
      expect(adapter.requests.first.uri.queryParameters['type'], 'ugoira');
      final List<Post> ranked = await client.page(
        query: {'tags': 'order:rank type:video'},
      );
      expect(ranked.single.ext, 'ugoira');
      expect(adapter.requests.last.uri.queryParameters['content'], 'ugoira');
      expect(adapter.requests.last.uri.queryParameters['mode'], 'daily');
    });

    test('hot r18 needs NSFW on and sign-in', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ranking.php',
          (_) => _json({
            'contents': [
              {
                'illust_id': 9,
                'title': 'Spicy',
                'url': thumb,
                'width': 800,
                'height': 600,
                'illust_page_count': 1,
                'user_id': 4242,
                'user_name': 'Artist',
              },
            ],
          }),
        ),
      ]);
      addTearDown(() => nsfwHiddenSwitch.value = false);
      nsfwHiddenSwitch.value = true;
      await expectLater(
        postClient(
          adapter,
          signedIn: true,
        ).page(query: {'tags': 'order:rank pixiv:popular-r18'}),
        throwsA(
          isA<PixivException>().having(
            (error) => error.message,
            'message',
            contains('hidden while NSFW is off'),
          ),
        ),
      );
      expect(adapter.requests, isEmpty);
      nsfwHiddenSwitch.value = false;
      await expectLater(
        postClient(
          adapter,
        ).page(query: {'tags': 'order:rank pixiv:popular-r18'}),
        throwsA(
          isA<PixivException>().having(
            (error) => error.message,
            'message',
            contains('needs sign-in'),
          ),
        ),
      );
      final List<Post> posts = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'order:rank pixiv:popular-r18'});
      expect(posts.single.rating, Rating.e);
      expect(adapter.requests.single.uri.queryParameters['mode'], 'daily_r18');
      expect(adapter.requests.single.uri.queryParameters['content'], 'illust');
      // popular.php?mode=r18 exists only in the phone browser
      // (Okami 2026-12-10): never fetch that desktop-missing
      // page; the ranking read presents as mobile.
      expect(adapter.requests.single.uri.path, '/ranking.php');
      expect(
        adapter.requests.single.headers['User-Agent'],
        pixivMobileUserAgent,
      );
    });

    test('combined hot interleaves daily and daily_r18', () async {
      Map<String, dynamic> rankingJson(List<int> ids) => {
        'contents': [
          for (final int id in ids)
            {
              'illust_id': id,
              'title': 'Ranked $id',
              'url': thumb,
              'width': 800,
              'height': 600,
              'illust_page_count': 1,
              'user_id': 4242,
              'user_name': 'Artist',
            },
        ],
      };
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/ranking.php' &&
              options.uri.queryParameters['mode'] == 'daily_r18',
          (_) => _json(rankingJson([2, 12])),
        ),
        (
          (options) => options.uri.path == '/ranking.php',
          (_) => _json(rankingJson([1, 2, 3])),
        ),
      ]);
      addTearDown(() => nsfwHiddenSwitch.value = false);
      // Combined Hot (Okami 2026-12-11): Pixiv keeps one
      // ranking per mode, so Hot reads both and interleaves
      // them 1:1, daily first, deduped by artwork id. 2 is
      // in both lists: the interleave serves its spicy copy
      // first (position 2, before the safe copy), so the
      // merged post carries Rating.e — the true rating for
      // a work in daily_r18.
      final List<Post> posts = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'order:rank'});
      expect(posts.map((post) => post.id), [1, 2, 12, 3]);
      expect(posts.map((post) => post.rating), [
        Rating.s,
        Rating.e,
        Rating.e,
        Rating.s,
      ]);
      expect(adapter.requests, hasLength(2));
      expect(
        adapter.requests.map((request) => request.uri.queryParameters['mode']),
        ['daily', 'daily_r18'],
      );
      expect(adapter.requests.last.headers['User-Agent'], pixivMobileUserAgent);
    });

    test('combined hot is daily-only with NSFW off', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ranking.php',
          (_) => _json({
            'contents': [
              {
                'illust_id': 1,
                'title': 'Ranked',
                'url': thumb,
                'width': 800,
                'height': 600,
                'illust_page_count': 1,
                'user_id': 4242,
                'user_name': 'Artist',
              },
            ],
          }),
        ),
      ]);
      addTearDown(() => nsfwHiddenSwitch.value = false);
      nsfwHiddenSwitch.value = true;
      final List<Post> posts = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'order:rank'});
      expect(posts.single.id, 1);
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.uri.queryParameters['mode'], 'daily');
    });

    test('combined hot falls back to daily when r18 fails', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/ranking.php' &&
              options.uri.queryParameters['mode'] == 'daily_r18',
          (_) => _json({'error': true, 'message': 'need sign-in'}),
        ),
        (
          (options) => options.uri.path == '/ranking.php',
          (_) => _json({
            'contents': [
              {
                'illust_id': 1,
                'title': 'Ranked',
                'url': thumb,
                'width': 800,
                'height': 600,
                'illust_page_count': 1,
                'user_id': 4242,
                'user_name': 'Artist',
              },
            ],
          }),
        ),
      ]);
      addTearDown(() => nsfwHiddenSwitch.value = false);
      // Signed in, but the R-18 leg answers an error (stale
      // session / challenge): Hot still serves daily instead
      // of failing the page.
      final List<Post> posts = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'order:rank'});
      expect(posts.single.id, 1);
      expect(adapter.requests, hasLength(2));
      // Guest: the R-18 leg is not even attempted.
      final List<Post> guest = await postClient(
        adapter,
      ).page(query: {'tags': 'order:rank'});
      expect(guest.single.id, 1);
      expect(adapter.requests, hasLength(3));
      expect(adapter.requests.last.uri.queryParameters['mode'], 'daily');
    });

    test('novels ranking maps rank_a without cover or tags', () {
      final List<Post> posts = pixivNovelsFromRanking({
        'error': false,
        'body': {
          'display_a': {
            'rank_a': [
              {
                'rank': 1,
                'id': '26849016',
                'title': 'Gold I Bring to Crown You Anew',
                'create_date': '2025-12-29T14:59:00+09:00',
                'user_id': '777',
                'user_name': 'Nara Moore',
                'comment': 'And thus arrived the first king.',
                'x_restrict': '0',
              },
              {
                'rank': 2,
                'id': '26849017',
                'title': 'Spicy sequel',
                'create_date': '2025-12-30T14:59:00+09:00',
                'user_id': '778',
                'user_name': 'Spicy Author',
                'comment': '',
                'x_restrict': '1',
              },
            ],
          },
        },
      });
      expect(posts.map((post) => post.id), [
        pixivNovelPostId(26849016),
        pixivNovelPostId(26849017),
      ]);
      expect(posts.first.ext, 'txt');
      expect(posts.first.sample, isNull);
      expect(posts.first.uploaderName, 'Nara Moore');
      expect(posts.first.rating, Rating.s);
      expect(posts.last.rating, Rating.e);
      expect(posts.first.description, contains('first king'));
    });

    test('hot on reading uses the novels ranking, combined', () async {
      expect(pixivSearchQuery('order:rank type:reading').ranking, isTrue);
      expect(pixivSearchQuery('type:reading').ranking, isFalse);
      Map<String, dynamic> novelRankingJson(List<int> ids) => {
        'error': false,
        'body': {
          'display_a': {
            'rank_a': [
              for (final int id in ids)
                {
                  'rank': 1,
                  'id': '$id',
                  'title': 'Ranked novel $id',
                  'create_date': '2025-12-29T14:59:00+09:00',
                  'user_id': '777',
                  'user_name': 'Author',
                  'comment': '',
                  'x_restrict': '0',
                },
            ],
          },
        },
      };
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/ajax/ranking/novel' &&
              options.uri.queryParameters['mode'] == 'daily_r18',
          (_) => _json(novelRankingJson([26849017])),
        ),
        (
          (options) => options.uri.path == '/ajax/ranking/novel',
          (_) => _json(novelRankingJson([26849016, 26849017])),
        ),
      ]);
      addTearDown(() => nsfwHiddenSwitch.value = false);
      final List<Post> posts = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'order:rank type:reading'});
      expect(posts.map((post) => post.id), [
        pixivNovelPostId(26849016),
        pixivNovelPostId(26849017),
      ]);
      expect(adapter.requests, hasLength(2));
      expect(
        adapter.requests.map((request) => request.uri.queryParameters['mode']),
        ['daily', 'daily_r18'],
      );
      // NSFW off: daily only, no R-18 leg attempted.
      nsfwHiddenSwitch.value = true;
      final List<Post> safe = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'order:rank type:reading'});
      expect(safe.map((post) => post.id), [
        pixivNovelPostId(26849016),
        pixivNovelPostId(26849017),
      ]);
      expect(adapter.requests, hasLength(3));
      expect(adapter.requests.last.uri.queryParameters['mode'], 'daily');
    });

    test('home on all combines discovery artworks and novels', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/discovery/artworks',
          (_) => _json({
            'error': false,
            'body': {
              'recommendedIllusts': [
                {'illustId': 123456789},
              ],
              'thumbnails': {
                'illust': [listItem()],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/discovery/novels',
          (_) => _json({
            'error': false,
            'body': {
              'recommendedNovelIds': [26849016],
              'thumbnails': {
                'novel': [novelBrief()],
              },
            },
          }),
        ),
      ]);
      final List<Post> home = await postClient(adapter, signedIn: true).page();
      expect(home.map((post) => post.id), [
        123456789,
        pixivNovelPostId(26849016),
      ]);
      expect(adapter.requests.map((request) => request.uri.path), [
        '/ajax/discovery/artworks',
        '/ajax/discovery/novels',
      ]);
      // A failed novels leg still serves the artworks.
      final _FakeAdapter artworksOnly = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/discovery/artworks',
          (_) => _json({
            'error': false,
            'body': {
              'recommendedIllusts': [
                {'illustId': 123456789},
              ],
              'thumbnails': {
                'illust': [listItem()],
              },
            },
          }),
        ),
      ]);
      final List<Post> fallback = await postClient(
        artworksOnly,
        signedIn: true,
      ).page();
      expect(fallback.map((post) => post.id), [123456789]);
    });

    test('home all/image/reading paginate past page 1', () async {
      // All/Image/Reading ended at "No more posts" after
      // one Discovery batch (Okami 2026-12-11, capturas
      // 916/915/914): page 2+ returned empty. Discovery
      // re-requests serve mostly-new batches (HAR
      // pixiv-discovery.har), deduped against the walk;
      // Discovery novels repeats whole (HAR
      // pixiv-discovery-novels.har), so Reading continues
      // on newest novels.
      int artworkCalls = 0;
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/discovery/artworks',
          (_) {
            artworkCalls++;
            final List<int> ids = switch (artworkCalls) {
              1 => [1, 2],
              2 => [2, 3],
              _ => [3, 4],
            };
            return _json({
              'error': false,
              'body': {
                'recommendedIllusts': [
                  for (final int id in ids) {'illustId': id},
                ],
                'thumbnails': {
                  'illust': [for (final int id in ids) listItem(id: id)],
                },
              },
            });
          },
        ),
        (
          (options) => options.uri.path == '/ajax/discovery/novels',
          (_) => _json({
            'error': false,
            'body': {
              'recommendedNovelIds': [5],
              'thumbnails': {
                'novel': [novelBrief(id: 5)],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/novel/new',
          (_) => _json({
            'error': false,
            'body': {
              'novels': [novelBrief(id: 6)],
              'lastId': '6',
            },
          }),
        ),
      ]);
      final PostClient client = postClient(adapter, signedIn: true);
      expect((await client.page()).map((post) => post.id), [
        1,
        pixivNovelPostId(5),
        2,
      ]);
      // Page 2: artworks batch [2,3] dedupes to [3], the
      // repeated novels batch dedupes away.
      expect((await client.page(page: 2)).map((post) => post.id), [3]);
      // Image chip paginates on its own walk.
      expect(
        (await client.page(query: {'tags': 'type:image'})).map((p) => p.id),
        [3, 4],
      );
      // Reading: page 1 Discovery, page 2 newest novels.
      expect(
        (await client.page(
          query: {'tags': 'type:reading'},
        )).map((post) => post.id),
        [pixivNovelPostId(5)],
      );
      expect(
        (await client.page(
          query: {'tags': 'type:reading'},
          page: 2,
        )).map((post) => post.id),
        [pixivNovelPostId(6)],
      );
      expect(
        adapter.requests
            .where((r) => r.uri.path == '/ajax/discovery/artworks')
            .length,
        3,
      );
    });

    test('home video reads all ugoira-tag posts, not discovery', () async {
      // Discovery carries 1-2 ugoira per 60 works, so the
      // Video chip showed 2 posts and "No more posts"
      // (Okami 2026-12-11, captura 913). Home Video and
      // Newest-by-users Video read the paginated ugoira-tag
      // search instead.
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/ajax/search/artworks/'),
          (_) => _json({
            'error': false,
            'body': {
              'illustManga': {
                'data': [
                  listItem(id: 11, illustType: 2),
                  listItem(id: 12, illustType: 0),
                  listItem(id: 13, illustType: 2),
                ],
              },
            },
          }),
        ),
      ]);
      final List<Post> home = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'type:video'}, page: 2);
      expect(home.map((post) => post.id), [11, 13]);
      expect(home.every((post) => post.ext == 'ugoira'), isTrue);
      expect(adapter.requests.single.uri.path, '/ajax/search/artworks/ugoira');
      expect(adapter.requests.single.uri.queryParameters, {
        'word': 'ugoira',
        'order': 'date_d',
        'mode': 'all',
        'p': '2',
        's_mode': 's_tag',
        'type': 'ugoira',
        'lang': 'en',
      });
      final List<Post> newest = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'pixiv:newest-by-users type:video'});
      expect(newest.map((post) => post.id), [11, 13]);
      expect(adapter.requests, hasLength(2));
      expect(
        adapter.requests.any(
          (request) => request.uri.path == '/ajax/discovery/artworks',
        ),
        isFalse,
      );
    });

    test('bookmarks tag filter sends the site exact parameters', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.contains('/illusts/bookmarks'),
          (_) => _json({
            'error': false,
            'body': {
              'works': [listItem(id: 7)],
            },
          }),
        ),
      ]);
      final List<Post> posts = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'fav:4242 favtag:%E6%9C%AA%E5%88%86%E9%A1%9E'});
      expect(posts.single.id, 7);
      final RequestOptions request = adapter.requests.single;
      expect(request.uri.queryParameters['tag'], '未分類');
      expect(request.uri.queryParameters['rest'], 'show');
      // The tagged request keeps the site's own shape
      // (order/mode, HAR pixiv-user-bookmarks.har) with the
      // tag set — dropping them left 未分類 showing the
      // unfiltered list (Okami 2026-12-11, captura 917).
      expect(request.uri.queryParameters['order'], 'desc');
      expect(request.uri.queryParameters['mode'], 'all');
      expect(request.uri.queryParameters['offset'], '0');
      expect(request.uri.queryParameters['limit'], '48');
      // All favourites for the owner merges public +
      // private (rest=show + rest=hide), so All differs
      // from the one public tag; the fake serves id 7 on
      // both legs and the merge dedupes it.
      final List<Post> all = await postClient(
        adapter,
        signedIn: true,
      ).page(query: {'tags': 'fav:4242'});
      expect(all.map((post) => post.id), [7]);
      final List<RequestOptions> unfiltered = adapter.requests.sublist(1);
      expect(unfiltered.map((r) => r.uri.queryParameters['rest']), [
        'show',
        'hide',
      ]);
      expect(
        unfiltered.every((r) => r.uri.queryParameters['tag'] == ''),
        isTrue,
      );
    });

    test('r18 source home, search and favorites stay r18', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/discovery/artworks',
          (_) => _json({
            'error': false,
            'body': {
              'recommendedIllusts': [
                {'illustId': 123456789},
              ],
              'thumbnails': {
                'illust': [listItem()],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/discovery/novels',
          (_) => _json({
            'error': false,
            'body': {
              'recommendedNovelIds': [26849016],
              'thumbnails': {
                'novel': [novelBrief(xRestrict: 1)],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path.startsWith('/ajax/search/artworks/'),
          (_) => _json({
            'error': false,
            'body': {
              'illustManga': {
                'data': [listItem()],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path.contains('/illusts/bookmarks'),
          (_) => _json({
            'error': false,
            'body': {
              'works': [
                listItem(id: 111, xRestrict: 0),
                listItem(id: 222, xRestrict: 1),
              ],
            },
          }),
        ),
      ]);
      addTearDown(() => nsfwHiddenSwitch.value = false);
      final PostClient client = postClient(adapter, signedIn: true, r18: true);
      // R-18 Home is Discovery with mode=r18 (Okami
      // 2026-12-10); Popular/ranking is Hot, not Home.
      // On All it combines artworks and novels Discovery,
      // both r18.
      final List<Post> home = await client.page();
      expect(home.map((post) => post.id), [
        123456789,
        pixivNovelPostId(26849016),
      ]);
      expect(home.map((post) => post.rating), [Rating.e, Rating.e]);
      expect(adapter.requests.first.uri.path, '/ajax/discovery/artworks');
      expect(adapter.requests.first.uri.queryParameters['mode'], 'r18');
      await client.page(query: {'tags': 'wolf rating:s'});
      expect(
        adapter.requests
            .firstWhere(
              (request) =>
                  request.uri.path.startsWith('/ajax/search/artworks/'),
            )
            .uri
            .queryParameters['mode'],
        'r18',
      );
      final List<Post> favs = await client.page(
        query: {'tags': 'fav:4242 favtag:wolf'},
      );
      expect(favs.map((post) => post.id), [222]);
      nsfwHiddenSwitch.value = true;
      await expectLater(
        client.page(),
        throwsA(
          isA<PixivException>().having(
            (error) => error.message,
            'message',
            contains('hidden while NSFW is off'),
          ),
        ),
      );
    });

    test('r18 home/video/reading paginate and stay explicit', () async {
      // Pixiv R-18 (Okami 2026-12-11, capturas 922 All,
      // 921 Video "No posts", 920 Image, 919 Reading):
      // the R-18 Discovery batch is small, repeats and
      // mixes safe works in, so All/Image/Reading ended
      // at "No more posts" and Video filtered it to
      // nothing. Home/Reading keep explicit-only and a
      // dry batch continues on newest (r18=true), page 1
      // included; Video reads the ugoira-tag search with
      // mode=r18.
      int artworkCalls = 0;
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/discovery/artworks',
          (_) {
            artworkCalls++;
            // Same mixed batch every time: one explicit,
            // one safe that must never show in R-18.
            return _json({
              'error': false,
              'body': {
                'recommendedIllusts': [
                  {'illustId': 1},
                  {'illustId': 2},
                ],
                'thumbnails': {
                  'illust': [
                    listItem(id: 1, xRestrict: 1),
                    listItem(id: 2, xRestrict: 0),
                  ],
                },
              },
            });
          },
        ),
        (
          (options) => options.uri.path == '/ajax/discovery/novels',
          (_) => _json({
            'error': false,
            'body': {
              'recommendedNovelIds': [5, 6],
              'thumbnails': {
                'novel': [
                  novelBrief(id: 5, xRestrict: 1),
                  novelBrief(id: 6, xRestrict: 0),
                ],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/illust/new',
          (_) => _json({
            'error': false,
            'body': {
              'illusts': [listItem(id: 3, xRestrict: 1)],
              'lastId': '3',
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/novel/new',
          (_) => _json({
            'error': false,
            'body': {
              'novels': [novelBrief(id: 7, xRestrict: 1)],
              'lastId': '7',
            },
          }),
        ),
        (
          (options) => options.uri.path.startsWith('/ajax/search/artworks/'),
          (_) => _json({
            'error': false,
            'body': {
              'illustManga': {
                'data': [
                  listItem(id: 11, illustType: 2, xRestrict: 1),
                  listItem(id: 12, illustType: 2, xRestrict: 0),
                ],
              },
            },
          }),
        ),
      ]);
      final PostClient client = postClient(adapter, signedIn: true, r18: true);
      // All page 1: explicit artwork + explicit novel only.
      expect((await client.page()).map((post) => post.id), [
        1,
        pixivNovelPostId(5),
      ]);
      // All page 2: repeated batch is dry, newest r18
      // artworks continue the grid instead of ending it.
      expect((await client.page(page: 2)).map((post) => post.id), [3]);
      expect(
        adapter.requests
            .where((r) => r.uri.path == '/ajax/illust/new')
            .every((r) => r.uri.queryParameters['r18'] == 'true'),
        isTrue,
      );
      // Image chip: same walk shape on its own key.
      expect(
        (await client.page(query: {'tags': 'type:image'})).map((p) => p.id),
        [1],
      );
      expect(
        (await client.page(
          query: {'tags': 'type:image'},
          page: 2,
        )).map((p) => p.id),
        [3],
      );
      // Reading: explicit novel, then newest r18 novels.
      expect(
        (await client.page(
          query: {'tags': 'type:reading'},
        )).map((post) => post.id),
        [pixivNovelPostId(5)],
      );
      expect(
        (await client.page(
          query: {'tags': 'type:reading'},
          page: 2,
        )).map((post) => post.id),
        [pixivNovelPostId(7)],
      );
      expect(
        adapter.requests
            .where((r) => r.uri.path == '/ajax/novel/new')
            .every((r) => r.uri.queryParameters['r18'] == 'true'),
        isTrue,
      );
      // Video: ugoira-tag search, mode=r18, explicit only.
      final List<Post> video = await client.page(query: {'tags': 'type:video'});
      expect(video.map((post) => post.id), [11]);
      final RequestOptions search = adapter.requests.last;
      expect(search.uri.path, '/ajax/search/artworks/ugoira');
      expect(search.uri.queryParameters['mode'], 'r18');
      expect(search.uri.queryParameters['type'], 'ugoira');
      expect(artworkCalls, greaterThan(1));
    });

    test(
      'home is discovery signed in and guest, followed is separate',
      () async {
        expect(pixivSearchQuery('').kind, PixivQueryKind.home);
        expect(pixivSearchQuery('order:rank').kind, PixivQueryKind.ranking);
        final _FakeAdapter adapter = _FakeAdapter([
          (
            (options) => options.uri.path == '/ajax/discovery/artworks',
            (_) => _json({
              'error': false,
              'body': {
                'recommendedIllusts': [
                  {'illustId': 123456789},
                ],
                'thumbnails': {
                  'illust': [listItem()],
                },
              },
            }),
          ),
          (
            (options) => options.uri.path == '/ajax/discovery/novels',
            (_) => _json({
              'error': false,
              'body': {
                'recommendedNovelIds': [26849016],
                'thumbnails': {
                  'novel': [novelBrief(xRestrict: 1)],
                },
              },
            }),
          ),
          (
            (options) => options.uri.path == '/ajax/follow_latest/illust',
            (_) => _json({
              'error': false,
              'body': {
                'page': {
                  'ids': [123456789],
                  'isLastPage': false,
                },
                'thumbnails': {
                  'illust': [listItem()],
                },
              },
            }),
          ),
          (
            (options) => options.uri.path == '/ajax/follow_latest/novel',
            (_) => _json({
              'error': false,
              'body': {
                'page': {
                  'ids': [26849016],
                  'isLastPage': true,
                },
                'thumbnails': {
                  'novel': [novelBrief()],
                },
              },
            }),
          ),
        ]);
        // Home reads Discovery with or without a session —
        // never follow_latest, never ranking. On All it
        // combines Discovery artworks and Discovery novels
        // (Okami 2026-12-11).
        final List<Post> home = await postClient(
          adapter,
          signedIn: true,
        ).page();
        expect(home.map((post) => post.id), [
          123456789,
          pixivNovelPostId(26849016),
        ]);
        expect(
          adapter.requests.map((request) => request.uri.path),
          containsAll(['/ajax/discovery/artworks', '/ajax/discovery/novels']),
        );
        final List<Post> guest = await postClient(adapter).page();
        expect(guest.map((post) => post.id), [
          123456789,
          pixivNovelPostId(26849016),
        ]);
        expect(
          adapter.requests.map((request) => request.uri.path),
          containsAll(['/ajax/discovery/artworks', '/ajax/discovery/novels']),
        );
        expect(
          adapter.requests.any(
            (request) => request.uri.path == '/ajax/follow_latest/illust',
          ),
          isFalse,
        );
        // Discovery serves illustration, manga and ugoira
        // (HAR pixiv-discovery.har: illustType 0/1/2), so
        // the Home chips filter one shared payload.
        expect(
          pixivPostsFromThumbnails({
            'body': {
              'recommendedIllusts': [
                {'illustId': 1},
                {'illustId': 2},
                {'illustId': 3},
              ],
              'thumbnails': {
                'illust': [
                  listItem(id: 1, illustType: 0),
                  listItem(id: 2, illustType: 1),
                  listItem(id: 3, illustType: 2),
                ],
              },
            },
          }, workType: 'ugoira').single.id,
          3,
        );
        expect(
          pixivPostsFromThumbnails({
            'body': {
              'recommendedIllusts': [
                {'illustId': 1},
                {'illustId': 2},
              ],
              'thumbnails': {
                'illust': [
                  listItem(id: 1, illustType: 0),
                  listItem(id: 2, illustType: 1),
                ],
              },
            },
          }, workType: 'manga').single.id,
          2,
        );
        // R-18 Home is Discovery with mode=r18, artworks and
        // novels combined.
        final List<Post> r18Home = await postClient(
          adapter,
          signedIn: true,
          r18: true,
        ).page();
        expect(r18Home.map((post) => post.id), [
          123456789,
          pixivNovelPostId(26849016),
        ]);
        expect(
          adapter.requests
              .where(
                (request) => request.uri.path == '/ajax/discovery/artworks',
              )
              .last
              .uri
              .queryParameters['mode'],
          'r18',
        );
        // Newest followed is its own section, signed-in only.
        final List<Post> followed = await postClient(
          adapter,
          signedIn: true,
        ).page(query: {'tags': 'pixiv:newest-followed'});
        expect(followed.single.id, 123456789);
        expect(adapter.requests.last.uri.path, '/ajax/follow_latest/illust');
        expect(adapter.requests.last.uri.queryParameters['p'], '1');
        await expectLater(
          postClient(adapter).page(query: {'tags': 'pixiv:newest-followed'}),
          throwsA(
            isA<PixivException>().having(
              (error) => error.message,
              'message',
              contains('sign-in'),
            ),
          ),
        );
        // Newest followed novels read follow_latest/novel.
        final List<Post> followedNovels = await postClient(
          adapter,
          signedIn: true,
        ).page(query: {'tags': 'pixiv:newest-followed type:reading'});
        expect(followedNovels.single.id, pixivNovelPostId(26849016));
        expect(adapter.requests.last.uri.path, '/ajax/follow_latest/novel');
      },
    );

    test('followed sends the site mode: all, safe, r18', () async {
      _FakeAdapter followedAdapter() => _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/follow_latest/illust',
          (_) => _json({
            'error': false,
            'body': {
              'page': {
                'ids': [123456789],
              },
              'thumbnails': {
                'illust': [listItem()],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/follow_latest/novel',
          (_) => _json({
            'error': false,
            'body': {
              'page': {
                'ids': [26849016],
              },
              'thumbnails': {
                'novel': [novelBrief()],
              },
            },
          }),
        ),
      ]);
      // NSFW on, general source: combined (mode=all).
      final _FakeAdapter combined = followedAdapter();
      await postClient(
        combined,
        signedIn: true,
      ).page(query: {'tags': 'pixiv:newest-followed'});
      expect(combined.requests.last.uri.queryParameters['mode'], 'all');
      // NSFW off: safe only, server-side.
      final _FakeAdapter safe = followedAdapter();
      addTearDown(() => nsfwHiddenSwitch.value = false);
      nsfwHiddenSwitch.value = true;
      await postClient(
        safe,
        signedIn: true,
      ).page(query: {'tags': 'pixiv:newest-followed'});
      expect(safe.requests.last.uri.queryParameters['mode'], 'safe');
      await postClient(
        safe,
        signedIn: true,
      ).page(query: {'tags': 'pixiv:newest-followed type:reading'});
      expect(safe.requests.last.uri.path, '/ajax/follow_latest/novel');
      expect(safe.requests.last.uri.queryParameters['mode'], 'safe');
      nsfwHiddenSwitch.value = false;
      // R-18 source: r18 only.
      final _FakeAdapter r18 = followedAdapter();
      await postClient(
        r18,
        signedIn: true,
        r18: true,
      ).page(query: {'tags': 'pixiv:newest-followed'});
      expect(r18.requests.last.uri.queryParameters['mode'], 'r18');
    });

    test('r18 manga/rankings read ranking; new/following legacy', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ranking.php',
          (_) => _json({
            'contents': [
              {
                'illust_id': 9,
                'title': 'Spicy manga',
                'url': thumb,
                'width': 800,
                'height': 600,
                'illust_page_count': 12,
                'user_id': 4242,
                'user_name': 'Artist',
              },
            ],
          }),
        ),
        (
          (options) =>
              options.uri.path == '/new_illust_r18.php' ||
              options.uri.path == '/bookmark_new_illust.php',
          (_) => _html(
            '<a href="/artworks/123456789">'
            '<img src="$thumb"></a>',
          ),
        ),
      ]);
      final PostClient client = postClient(adapter, signedIn: true, r18: true);
      // Hot in the R-18 source is the daily R-18 ranking;
      // a bare type:manga on Home reads Discovery instead.
      await client.page(query: {'tags': 'order:rank type:manga'});
      expect(adapter.requests.last.uri.queryParameters['mode'], 'daily_r18');
      expect(adapter.requests.last.uri.queryParameters['content'], 'manga');
      expect(adapter.requests.last.headers['User-Agent'], pixivMobileUserAgent);
      await client.page(query: {'tags': 'pixiv:r18-rankings type:video'});
      expect(adapter.requests.last.uri.queryParameters['content'], 'ugoira');
      final List<Post> fresh = await client.page(
        query: {'tags': 'pixiv:r18-new'},
      );
      expect(fresh.single.id, 123456789);
      expect(fresh.single.rating, Rating.e);
      expect(adapter.requests.last.uri.path, '/new_illust_r18.php');
      expect(adapter.requests.last.headers['User-Agent'], pixivMobileUserAgent);
      final List<Post> following = await client.page(
        query: {'tags': 'pixiv:r18-following'},
      );
      expect(following.single.id, 123456789);
      expect(adapter.requests.last.uri.path, '/bookmark_new_illust.php');
      expect(adapter.requests.last.uri.queryParameters['mode'], 'r18');
    });

    test('newest by users chains lastId cursor, manga and novels', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/illust/new',
          (options) => _json({
            'error': false,
            'body': {
              'illusts': [
                listItem(
                  id: options.uri.queryParameters['lastId'] == '0' ? 100 : 90,
                ),
              ],
              'lastId': options.uri.queryParameters['lastId'] == '0'
                  ? '100'
                  : '90',
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/novel/new',
          (_) => _json({
            'error': false,
            'body': {
              'novels': [
                {
                  'id': 77,
                  'title': 'Fresh novel',
                  'url': thumb,
                  'userId': '4242',
                  'userName': 'Artist',
                  'xRestrict': 0,
                  'tags': ['furry'],
                },
              ],
              'lastId': '77',
            },
          }),
        ),
      ]);
      final PostClient client = postClient(adapter);
      final List<Post> first = await client.page(
        query: {'tags': 'pixiv:newest-by-users type:manga'},
      );
      expect(first.single.id, 100);
      expect(adapter.requests.last.uri.queryParameters['type'], 'manga');
      expect(adapter.requests.last.uri.queryParameters['r18'], 'false');
      expect(adapter.requests.last.uri.queryParameters['lastId'], '0');
      final List<Post> second = await client.page(
        page: 2,
        query: {'tags': 'pixiv:newest-by-users type:manga'},
      );
      expect(second.single.id, 90);
      expect(adapter.requests.last.uri.queryParameters['lastId'], '100');
      final List<Post> novels = await client.page(
        query: {'tags': 'pixiv:newest-by-users type:reading'},
      );
      expect(novels.single.id, pixivNovelPostId(77));
      expect(adapter.requests.last.uri.path, '/ajax/novel/new');
    });

    test('author works paginate ids newest first with ids[]', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.endsWith('/profile/all'),
          (_) => _json({
            'error': false,
            'body': {
              'illusts': {'10': null, '12': null},
              'manga': {'11': null},
            },
          }),
        ),
        (
          (options) => options.uri.path.endsWith('/profile/illusts'),
          (_) => _json({
            'error': false,
            'body': {
              'works': {
                '10': listItem(id: 10),
                '11': listItem(id: 11),
                '12': listItem(id: 12),
              },
            },
          }),
        ),
      ]);
      final List<Post> posts = await postClient(
        adapter,
      ).page(query: {'tags': 'user:4242'});
      expect(posts.map((post) => post.id), [12, 11, 10]);
      expect(adapter.requests.last.uri.queryParametersAll['ids[]'], [
        '12',
        '11',
        '10',
      ]);
    });

    test('§346 author uploads page past profile/top few', () async {
      // 60 ids: page 1 fills 48, page 2 serves the rest —
      // never "No more posts" after the recent few.
      final List<int> allIds = [for (int i = 60; i >= 1; i--) i];
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.endsWith('/profile/all'),
          (_) => _json({
            'error': false,
            'body': {
              'illusts': {for (final int id in allIds) '$id': null},
              'manga': <String, Object?>{},
            },
          }),
        ),
        (
          (options) => options.uri.path.endsWith('/profile/illusts'),
          (options) => _json({
            'error': false,
            'body': {
              'works': {
                for (final String id
                    in options.uri.queryParametersAll['ids[]']!)
                  id: listItem(id: int.parse(id)),
              },
            },
          }),
        ),
      ]);
      final PostClient client = postClient(adapter);
      final List<Post> first = await client.page(
        query: {'tags': 'user:31981350'},
      );
      expect(first, hasLength(48));
      expect(first.first.id, 60);
      final List<Post> second = await client.page(
        page: 2,
        query: {'tags': 'user:31981350'},
      );
      expect(second.map((post) => post.id), [for (int i = 12; i >= 1; i--) i]);
      final List<Post> third = await client.page(
        page: 3,
        query: {'tags': 'user:31981350'},
      );
      expect(third, isEmpty);
    });

    test(
      'bookmarks paginate by offset and favorites require session',
      () async {
        final _FakeAdapter adapter = _FakeAdapter([
          (
            (options) => options.uri.path.endsWith('/illusts/bookmarks'),
            (_) => _json({
              'error': false,
              'body': {
                'works': [listItem(id: 7)],
              },
            }),
          ),
        ]);
        final List<Post> posts = await postClient(
          adapter,
          signedIn: true,
        ).favorites(page: 2);
        expect(posts.single.id, 7);
        // All favourites merges public + private legs, both
        // paginating by the same offset.
        expect(adapter.requests, hasLength(2));
        expect(adapter.requests.map((r) => r.uri.queryParameters['rest']), [
          'show',
          'hide',
        ]);
        expect(
          adapter.requests.every(
            (r) =>
                r.uri.queryParameters['offset'] == '48' &&
                r.uri.queryParameters['limit'] == '48',
          ),
          isTrue,
        );

        final _FakeAdapter blocked = _FakeAdapter([]);
        await expectLater(
          postClient(blocked, usernameWithoutSession: true).favorites(),
          throwsA(isA<PixivException>()),
        );
        expect(blocked.requests, isEmpty);
      },
    );

    test('detail child and parent pages fetch page images', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/illust/123456789',
          (_) => _json(detail()),
        ),
        (
          (options) => options.uri.path == '/ajax/illust/123456789/pages',
          (_) => _json({'error': false, 'body': pages()}),
        ),
      ]);
      final PostClient client = postClient(adapter);
      final Post child = await client.get(id: pixivPagePostId(123456789, 2));
      expect(child.file, contains('_p2.png'));
      final List<Post> children = await client.page(
        query: {'tags': 'parent:123456789'},
      );
      expect(children.map((post) => post.id), [
        pixivPagePostId(123456789, 1),
        pixivPagePostId(123456789, 2),
      ]);
    });

    test('byTags merges subscribed tags instead of AND searching', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/ajax/search/artworks/'),
          (options) {
            final String word = options.uri.queryParameters['word']!;
            final List<Map<String, dynamic>> data = word == 'furry'
                ? [
                    listItem(id: 1, createDate: '2026-01-01T00:00:00Z'),
                    listItem(id: 2, createDate: '2026-01-03T00:00:00Z'),
                  ]
                : [
                    listItem(id: 2, createDate: '2026-01-03T00:00:00Z'),
                    listItem(id: 3, createDate: '2026-01-04T00:00:00Z'),
                  ];
            return _json({
              'error': false,
              'body': {
                'illustManga': {'data': data},
              },
            });
          },
        ),
      ]);
      final List<Post> posts = await postClient(
        adapter,
      ).byTags(tags: ['furry', 'wolf', 'rating:e']);
      expect(posts.map((post) => post.id), [3, 2, 1]);
      expect(adapter.requests, hasLength(2));
    });

    test('bookmark add and delete send CSRF token and payloads', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.method == 'GET' && options.uri.path == '/',
          (_) => _html(nextDataHtml(pixivId: '4242', token: 'csrf-token')),
        ),
        (
          (options) => options.uri.path.endsWith('/bookmarks/add'),
          (_) => _json({
            'error': false,
            'body': {'last_bookmark_id': 987},
          }),
        ),
        (
          (options) => options.uri.path.endsWith('/bookmarks/delete'),
          (_) => _json({'error': false, 'body': {}}),
        ),
      ]);
      final PostClient client = postClient(adapter, signedIn: true);
      await client.addFavorite(123456789);
      await client.removeFavorite(123456789);
      final List<RequestOptions> writes = adapter.requests
          .where((request) => request.method == 'POST')
          .toList();
      expect(writes, hasLength(2));
      expect(writes.first.headers['x-csrf-token'], 'csrf-token');
      expect(
        writes.first.headers['Referer'],
        'https://www.pixiv.net/artworks/123456789',
      );
      expect(writes.first.headers['Origin'], 'https://www.pixiv.net');
      expect((writes.first.data as Map)['illust_id'], '123456789');
      expect((writes.last.data as Map)['bookmark_id'], '987');
    });

    test('cold un-bookmark learns bookmark id from detail', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.method == 'GET' && options.uri.path == '/',
          (_) => _html(nextDataHtml(pixivId: '4242', token: 'csrf-token')),
        ),
        (
          (options) => options.uri.path == '/ajax/illust/123456789',
          (_) => _json(detail()),
        ),
        (
          (options) => options.uri.path.endsWith('/bookmarks/delete'),
          (_) => _json({'error': false, 'body': {}}),
        ),
      ]);
      await postClient(
        adapter,
        signedIn: true,
      ).removeFavorite(pixivPagePostId(123456789, 2));
      final RequestOptions write = adapter.requests.last;
      expect((write.data as Map)['bookmark_id'], '987');
    });

    test('guest bookmark and favorites fail before network', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final PostClient client = postClient(adapter);
      await expectLater(
        client.addFavorite(123456789),
        throwsA(isA<PixivException>()),
      );
      await expectLater(client.favorites(), throwsA(isA<PixivException>()));
      expect(adapter.requests, isEmpty);
    });

    test('guest 403 challenge and ajax errors are readable', () async {
      final _FakeAdapter challenged = _FakeAdapter([
        (
          (_) => true,
          (_) => _html('<title>Just a moment...</title>', status: 403),
        ),
      ]);
      await expectLater(
        postClient(challenged).page(query: {'tags': 'furry'}),
        throwsA(isA<PixivChallengeException>()),
      );

      final _FakeAdapter ajaxError = _FakeAdapter([
        (
          (_) => true,
          (_) => _json({'error': true, 'message': 'not found'}, status: 404),
        ),
      ]);
      await expectLater(
        postClient(ajaxError).get(id: 123),
        throwsA(
          isA<PixivException>().having(
            (error) => error.message,
            'message',
            contains('not found'),
          ),
        ),
      );
    });

    test('fetch by link resolves artwork and ignores user links', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/illust/123456789',
          (_) => _json(detail()),
        ),
      ]);
      final Dio dio = _dio(adapter);
      expect(
        (await fetchPixivPostByLink(
          dio,
          'https://www.pixiv.net/artworks/123456789',
        ))?.id,
        123456789,
      );
      expect(
        await fetchPixivPostByLink(dio, 'https://www.pixiv.net/users/4242'),
        isNull,
      );
    });

    test('novel search, discovery and detail fetch as Reading', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.startsWith('/ajax/search/novels/'),
          (_) => _json({
            'error': false,
            'body': {
              'novel': {
                'data': [novelBrief()],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/discovery/novels',
          (_) => _json({
            'error': false,
            'body': {
              'recommendedNovelIds': [5],
              'thumbnails': {
                'novel': [novelBrief(id: 5)],
              },
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/novel/26849016',
          (_) => _json(novelDetail()),
        ),
      ]);
      final PostClient client = postClient(adapter);
      final List<Post> found = await client.page(
        query: {'tags': 'wolf type:reading rating:s'},
      );
      expect(found.single.ext, 'txt');
      expect(adapter.requests.first.uri.queryParameters['mode'], 'safe');
      final List<Post> discovered = await client.page(
        query: {'tags': 'type:reading'},
      );
      expect(discovered.single.id, pixivNovelPostId(5));
      final Post detailPost = await client.get(id: pixivNovelPostId(26849016));
      expect(detailPost.description, contains('Wake up, lazybones.'));
      expect(
        (await fetchPixivPostByLink(
          _dio(adapter),
          'https://www.pixiv.net/novel/show.php?id=26849016',
        ))?.ext,
        'txt',
      );
    });

    test('user client loads profile and searches users', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/user/4242',
          (_) => _json({
            'error': false,
            'body': {
              'userId': 4242,
              'name': 'Artist Name',
              'imageBig': 'https://i.pximg.net/avatar.jpg',
              'comment': 'Hello',
            },
          }),
        ),
        (
          (options) => options.uri.path.startsWith('/ajax/search/users/'),
          (_) => _json({
            'error': false,
            'body': {
              'users': [
                {
                  'userId': 4242,
                  'profileImageUrl': 'https://i.pximg.net/avatar.jpg',
                },
              ],
            },
          }),
        ),
      ]);
      final UserClient client = userClient(adapter);
      expect((await client.getByName(name: '4242')).name, '4242');
      expect(
        (await client.page(
          query: {'search[name_matches]': 'Artist'},
        )).single.name,
        '4242',
      );
      // A display name no longer throws the raw numeric-id
      // error: it resolves through user search first (the
      // fixture carries no userName, so the first result
      // wins) and then opens the numeric id.
      expect((await client.getByName(name: 'Artist Name')).id, 4242);
    });

    test('pixiv own profile resolves display name from session', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/user/24986771',
          (_) => _json({
            'error': false,
            'body': {
              'userId': 24986771,
              'name': 'okamiarata',
              'imageBig': 'https://i.pximg.net/avatar.jpg',
              'comment': 'Hello',
            },
          }),
        ),
        (
          (options) => options.uri.path.startsWith('/ajax/search/users/'),
          (_) => _json({
            'error': false,
            'body': {'users': []},
          }),
        ),
      ]);
      // Own display name resolves to the numeric id carried
      // by the saved session (PHPSESSID <userId>_<token>),
      // never hardcoded — the profile opens instead of
      // failing with the numeric-id error (Okami 2026-12-11).
      final UserClient signedIn = userClient(
        adapter,
        username: 'okamiarata',
        signedIn: true,
      );
      expect((await signedIn.getByName(name: 'okamiarata')).id, 24986771);
      expect(adapter.requests.single.uri.path, '/ajax/user/24986771');
      // Without a session the own name cannot resolve: an
      // honest sign-in error, not the raw numeric-id text.
      final UserClient guest = userClient(adapter, username: 'okamiarata');
      await expectLater(
        guest.getByName(name: 'okamiarata'),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message,
            'message',
            contains('sign-in'),
          ),
        ),
      );
      // An unknown display name searches first and fails
      // honestly when nothing matches.
      await expectLater(
        guest.getByName(name: 'Nobody Here'),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message,
            'message',
            contains('Could not find a Pixiv user named'),
          ),
        ),
      );
    });

    test('forum client guards Pixiv before Philomena endpoints', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final TopicClient client = TopicClient(
        dio: _dio(adapter),
        identity: const Identity(
          id: 1,
          host: 'https://www.pixiv.net',
          username: null,
          headers: null,
        ),
      );
      await expectLater(client.philomenaForums(), throwsUnsupportedError);
      await expectLater(
        client.philomenaTopics(forum: 'general'),
        throwsUnsupportedError,
      );
      await expectLater(
        client.philomenaTopicPosts(forum: 'general', topic: '1'),
        throwsUnsupportedError,
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('pixiv transport cookies', () {
    test('strip keeps the session, drops clearance and bm', () {
      expect(
        cookieHeaderWithoutPixivTransport(
          'PHPSESSID=4242_token; cf_clearance=accounts; __cf_bm=bm; '
          'p_ab_id=1',
        ),
        'PHPSESSID=4242_token; p_ab_id=1',
      );
      expect(cookieHeaderWithoutPixivTransport('PHPSESSID=4242_token'), isNull);
      expect(cookieHeaderWithoutPixivTransport(null), isNull);
    });

    test('fold rotates session/clearance, rejects guest mint', () {
      expect(
        refreshPixivSessionCookies('PHPSESSID=4242_old; cf_clearance=old', [
          'PHPSESSID=4242_new; Path=/; Secure',
          'cf_clearance=fresh; Path=/',
          'other=ignored; Path=/',
        ]),
        'PHPSESSID=4242_new; cf_clearance=fresh',
      );
      // A guest mint or another user never overwrites the session.
      expect(
        refreshPixivSessionCookies('PHPSESSID=4242_old', [
          'PHPSESSID=guestmint; Path=/',
        ]),
        isNull,
      );
      expect(
        refreshPixivSessionCookies('PHPSESSID=4242_old', [
          'PHPSESSID=9999_token; Path=/',
        ]),
        isNull,
      );
      // No stored signed session: nothing refreshes.
      expect(
        refreshPixivSessionCookies('cf_clearance=old', [
          'PHPSESSID=4242_token; Path=/',
        ]),
        isNull,
      );
    });

    test('challenge diagnostic carries status and kind only', () {
      const PixivChallengeException e = PixivChallengeException(
        pixivChallengeHelp,
        'challenge-page',
        403,
      );
      expect(e.diagnostic, 'HTTP 403 · challenge-page');
    });
  });
  group('Pixiv collections and feed', () {
    const String collectionHtml =
        '<html><head><title>NEKO NO ONE-SAN - pixiv</title>'
        '<meta property="og:title" content="NEKO NO ONE-SAN">'
        '<meta property="og:description" content="A cat collection.">'
        '<meta property="og:image" content="https://i.pximg.net/c/540x540_70/custom-thumb/img/2024/10/28/19/49/54/123762075_p0_custom1200.jpg">'
        '</head><body>'
        '<a href="/artworks/123762075"><img src="https://i.pximg.net/c/540x540_70/custom-thumb/img/2024/10/28/19/49/54/123762075_p0_custom1200.jpg" alt="cat 2"></a>'
        '<a href="/users/15298911">artist-name</a>'
        '<a href="/artworks/122511390"><img src="https://i.pximg.net/c/250x250_80_a2/img-master/img/2024/09/17/07/38/09/122511390_p0_square1200.jpg"></a>'
        '<a href="/users/15298911">artist-name</a>'
        '<a href="/artworks/123762075">dup</a>'
        '</body></html>';

    test('collection link parses with string id', () {
      final PixivLink? link = parsePixivLink(
        'https://www.pixiv.net/collections/67319403105675199155',
      );
      expect(link?.kind, 'collection');
      expect(link?.collectionId, '67319403105675199155');
      expect(
        link?.url,
        'https://www.pixiv.net/collections/67319403105675199155',
      );
      final Link? appLink = const PixivLinkParser().parse(link!.url);
      expect(appLink?.type, LinkType.pool);
      expect(appLink?.id, link.url);
    });

    test('collection page parses ordered works, artist, cover', () {
      final PixivCollection? collection = pixivCollectionFromHtml(
        collectionHtml,
        '67319403105675199155',
      );
      expect(collection, isNotNull);
      expect(collection!.title, 'NEKO NO ONE-SAN');
      expect(collection.description, 'A cat collection.');
      expect(collection.artistId, 15298911);
      expect(collection.artistName, 'artist-name');
      expect(collection.posts.map((p) => p.id), [123762075, 122511390]);
      expect(collection.posts.first.preview, contains('123762075_p0'));
      expect(collection.posts.first.uploaderName, 'artist-name');
      expect(collection.cover, contains('123762075_p0'));
    });

    test('collection page without works is null', () {
      expect(pixivCollectionFromHtml('<html>login</html>', '1'), isNull);
    });

    test('collections index parses entries in order', () {
      final List<PixivCollectionEntry> entries = pixivCollectionsFromHtml(
        '<a href="/collections/111"><img src="https://i.pximg.net/a/1_p0.jpg">First</a>'
        '<a href="/en/collections/222">Second</a>'
        '<a href="/collections/111">dup</a>',
      );
      expect(entries.map((e) => e.id), ['111', '222']);
      expect(entries.first.title, 'First');
      expect(entries.first.cover, contains('pximg'));
    });

    test('collection ajax tiles and index ajax parse', () {
      final PixivCollection? collection = pixivCollectionFromAjax({
        'error': false,
        'body': {
          'data': {
            'detail': {
              'tiles': [
                {'type': 'Text'},
                {'type': 'Work', 'workType': 'illust', 'workId': '123456789'},
              ],
            },
          },
          'thumbnails': {
            'illust': [listItem()],
            'collection': [
              {
                'id': '999',
                'title': 'My collection',
                'userId': 4242,
                'userName': 'Artist',
                'thumbnailImageUrl': thumb,
              },
            ],
          },
        },
      }, '999');
      expect(collection?.title, 'My collection');
      expect(collection?.posts.single.id, 123456789);
      expect(collection?.artistId, 4242);
      final List<PixivCollectionEntry> entries = pixivCollectionsFromAjax({
        'error': false,
        'body': {
          'page': {
            'recommendCollectionIds': ['999'],
            'everyoneCollectionIds': ['888'],
          },
          'thumbnails': {
            'collection': [
              {'id': '888', 'title': 'Everyone', 'thumbnailImageUrl': thumb},
              {'id': '999', 'title': 'Mine', 'thumbnailImageUrl': thumb},
            ],
          },
        },
      });
      expect(entries.map((e) => e.id), ['999', '888']);
    });

    test('collections index link parses to the Pools page', () {
      for (final String url in [
        'https://www.pixiv.net/collections',
        'https://www.pixiv.net/collection',
        'https://www.pixiv.net/en/collections',
      ]) {
        final PixivLink? link = parsePixivLink(url);
        expect(link?.kind, 'collections-index', reason: url);
        expect(link?.url, 'https://www.pixiv.net/collections', reason: url);
        final Link? appLink = const PixivLinkParser().parse(link!.url);
        expect(appLink?.type, LinkType.pool, reason: url);
        expect(appLink?.id, link.url, reason: url);
      }
      // A locale prefix drops with two segments too
      // (/en/collections has only two): the guard that handled
      // /en/artworks/... used to require three segments.
      expect(
        parsePixivLink('https://www.pixiv.net/en/following')?.kind,
        'newest-followed',
      );
    });

    test('collection ajax reads caption, tags, counts and novel tiles', () {
      final PixivCollection? collection = pixivCollectionFromAjax({
        'error': false,
        'body': {
          'tagTranslation': {
            'ポケモン': {'en': 'Pokémon'},
          },
          'data': {
            'detail': {
              'tags': {
                'tags': [
                  {
                    'tag': 'ポケモン',
                    'translation': {'en': 'Pokémon'},
                  },
                  {'tag': 'エーフィ', 'translation': null},
                ],
              },
              'tiles': [
                {'type': 'Text'},
                {'type': 'Work', 'workType': 'illust', 'workId': '123456789'},
                {'type': 'Work', 'workType': 'novel', 'workId': '26849016'},
              ],
            },
            'userCollections': {
              '999': {
                'id': '999',
                'title': 'My collection',
                'caption': 'A favourite collection!',
                'tags': ['ポケモン', 'エーフィ'],
                'userId': 4242,
                'userName': 'Artist',
                'thumbnailImageUrl': thumb,
                'bookmarkCount': 2,
                'viewCount': 18,
                'publishedDateTime': '2026-12-10 19:20:00',
              },
            },
          },
          'thumbnails': {
            'illust': [listItem()],
            'novel': [novelBrief()],
            'collection': [
              {
                'id': '999',
                'title': 'My collection',
                'userId': 4242,
                'userName': 'Artist',
                'thumbnailImageUrl': thumb,
              },
            ],
          },
        },
      }, '999');
      expect(collection?.title, 'My collection');
      expect(collection?.description, 'A favourite collection!');
      expect(collection?.tags.map((t) => t.tag), ['ポケモン', 'エーフィ']);
      expect(collection?.tags.first.translation, 'Pokémon');
      expect(collection?.tags.last.translation, isNull);
      expect(collection?.likeCount, 2);
      expect(collection?.viewCount, 18);
      expect(collection?.publishedAt, '2026-12-10 19:20:00');
      // Tiles stay in served order, novels included.
      expect(collection?.posts.length, 2);
      expect(collection?.posts.first.id, 123456789);
      expect(collection?.posts.last.id, pixivNovelPostId(26849016));
    });

    test('collections index fallback reads /collections', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/top/collection',
          (_) => _json({'error': true, 'message': 'boom'}),
        ),
        (
          (options) => options.uri.path == '/collections',
          (_) => _html(
            '<a href="/collections/111">First</a>'
            '<a href="/collections/222">Second</a>',
          ),
        ),
      ]);
      final List<PixivCollectionEntry> entries = await fetchPixivCollections(
        _dio(adapter),
      );
      expect(entries.map((e) => e.id), ['111', '222']);
      expect(adapter.requests.map((r) => r.uri.path), contains('/collections'));
    });

    test('illustType is recorded by the illust parsers', () {
      expect(pixivIllustTypeOf(555001), isNull);
      pixivPostFromListItem(listItem(id: 555001, illustType: 1));
      expect(pixivIllustTypeOf(555001), 1);
      pixivPostsFromRanking({
        'contents': [
          {
            'illust_id': 555002,
            'illust_type': 1,
            'illust_page_count': 5,
            'url': thumb,
            'title': 'Manga work',
            'user_id': 4242,
            'user_name': 'Artist',
          },
        ],
      });
      expect(pixivIllustTypeOf(555002), 1);
      pixivPostFromDetail({
        'body': {
          'illustId': 555003,
          'illustType': 0,
          'pageCount': 4,
          'title': 'Illustration work',
          'userId': 4242,
          'userName': 'Artist',
          'urls': {'regular': sample, 'small': thumb},
        },
      });
      expect(pixivIllustTypeOf(555003), 0);
    });

    test('pool posts keeps only multi-page works', () {
      final List<Post> posts = [
        pixivPostFromListItem(listItem(id: 555011, pageCount: 1))!,
        pixivPostFromListItem(listItem(id: 555012, pageCount: 4))!,
        pixivPostFromListItem(listItem(id: 555013, pageCount: 2))!,
      ];
      expect(pixivPoolPosts(posts).map((post) => post.id), [555012, 555013]);
    });

    test('pools search legs and merge find the legoshi pool', () {
      // §103 (Okami 2026-12-12): Pools search legoshi must
      // find the 2-page pool of post #149699011 (tags
      // R-18/獣人/ケモノ/BEASTARS/レゴシ/レゴジャック) like
      // Gallery does — all-types leg plus manga leg, merged
      // without duplicates or single-page works.
      expect(pixivPoolSearchQueries('legoshi'), [
        'legoshi',
        'legoshi type:manga',
      ]);
      expect(pixivPoolSearchQueries('legoshi type:manga'), [
        'legoshi type:manga',
      ]);
      final Post pool = pixivPostFromListItem(
        listItem(id: 149699011, pageCount: 2),
      )!;
      final Post single = pixivPostFromListItem(
        listItem(id: 149699012, pageCount: 1),
      )!;
      final List<Post> merged = pixivPoolSearchMerge(
        pixivPoolSearchMerge(const [], [single]),
        [pool, pool],
      );
      expect(merged.map((post) => post.id), [149699011]);
    });

    test('detail and pages load serves illustType and pages', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/ajax/illust/555004',
          (_) => _json({
            'error': false,
            'body': {
              'illustId': 555004,
              'illustType': 1,
              'pageCount': 2,
              'title': 'Manga work',
              'userId': 4242,
              'userName': 'Artist',
              'urls': {'regular': sample, 'small': thumb},
            },
          }),
        ),
        (
          (options) => options.uri.path == '/ajax/illust/555004/pages',
          (_) => _json({
            'error': false,
            'body': [
              {
                'urls': {'regular': sample, 'small': thumb},
              },
              {
                'urls': {'regular': sample, 'small': thumb},
              },
            ],
          }),
        ),
      ]);
      final loaded = await pixivIllustDetailAndPages(_dio(adapter), 555004);
      expect(loaded.illustType, 1);
      expect(loaded.pages.length, 2);
      expect(
        pixivPostFromDetail(loaded.detail, page: 1, pages: loaded.pages),
        isNotNull,
      );
    });

    test('stacc json timeline items link artworks', () {
      final items = pixivFeedItemsFromJson({
        'stacc': {
          'timeline': {
            '100': {'class': 'status', 'id': '7'},
          },
          'status': {
            '7': {
              'id': '7',
              'type': 'add_illust',
              'post_user': '4242',
              'ref_illust': '123456789',
              'post_date': '2026-01-02 03:04:05',
            },
          },
          'illust': {
            '123456789': {
              'id': '123456789',
              'title': 'Moonlit wolf',
              'url': {'240': thumb},
            },
          },
          'user': {
            '4242': {'id': '4242', 'name': 'Artist'},
          },
        },
      });
      expect(items.single.link, 'https://www.pixiv.net/artworks/123456789');
      expect(items.single.title, 'Moonlit wolf');
      expect(items.single.summary, contains('Artist'));
      // Block hides the author in the feed too, from either
      // denylist form (canonical bang or legacy bare id).
      expect(pixivBlockedUserIds(['user:!4242', 'user:888', 'wolf']), {
        4242,
        888,
      });
      expect(
        pixivFeedItemsFromJson({
          'stacc': {
            'timeline': {
              '100': {'class': 'status', 'id': '7'},
            },
            'status': {
              '7': {
                'id': '7',
                'type': 'add_illust',
                'post_user': '4242',
                'ref_illust': '123456789',
              },
            },
            'illust': {
              '123456789': {'id': '123456789', 'title': 'Moonlit wolf'},
            },
            'user': {
              '4242': {'id': '4242', 'name': 'Artist'},
            },
          },
        }, blockedUserIds: pixivBlockedUserIds(['user:4242'])),
        isEmpty,
      );
      expect(
        pixivFeedUrlFromInput(
          'https://www.pixiv.net/stacc/my/home/favorite/activity',
        ),
        'pixiv://stacc/following',
      );
    });

    test('stacc link converts and items link artworks', () {
      expect(
        pixivFeedUrlFromInput('https://www.pixiv.net/stacc/'),
        pixivFeedUrl,
      );
      expect(pixivFeedUrlFromInput('https://www.pixiv.net/artworks/1'), isNull);
      final items = pixivFeedItemsFromHtml(collectionHtml);
      expect(items.map((i) => i.link), [
        'https://www.pixiv.net/artworks/123762075',
        'https://www.pixiv.net/artworks/122511390',
      ]);
      expect(items.first.imageUrl, contains('123762075_p0'));
      expect(items.first.feedUrl, pixivFeedUrl);
    });

    test('pixivision home and tag links become RSS; articles parse', () {
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/ja/'),
        pixivisionFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/en'),
        pixivisionEnFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/en/t/24'),
        'https://www.pixivision.net/en/t/24/rss',
      );
      expect(
        pixivisionFeedUrlFromInput(
          'https://www.pixivision.net/en/c/interview/rss',
        ),
        pixivisionInterviewFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/en/c/interview'),
        pixivisionInterviewFeedUrl,
      );
      expect(pixivisionInterviewFeedTitle, 'pixivision Interview (English)');
      expect(
        pixivisionFeedUrlFromInput(
          'https://www.pixivision.net/en/c/illustration/rss',
        ),
        pixivisionIllustrationFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/en/c/manga'),
        pixivisionMangaFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput(
          'https://www.pixivision.net/en/c/novels/rss',
        ),
        pixivisionNovelsFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput(
          'https://www.pixivision.net/en/c/how-to-draw/rss',
        ),
        pixivisionHowToDrawFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput(
          'https://www.pixivision.net/en/c/draw-step-by-step',
        ),
        pixivisionDrawStepByStepFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput(
          'https://www.pixivision.net/en/c/textures/rss',
        ),
        pixivisionTexturesFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/en/c/textures'),
        pixivisionTexturesFeedUrl,
      );
      expect(pixivisionTexturesFeedTitle, 'pixivision Textures (English)');
      expect(
        pixivisionFeedUrlFromInput(
          'https://www.pixivision.net/en/c/column/rss',
        ),
        pixivisionColumnFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/en/c/column'),
        pixivisionColumnFeedUrl,
      );
      expect(pixivisionColumnFeedTitle, 'pixivision Column (English)');
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/en/c/news/rss'),
        pixivisionNewsFeedUrl,
      );
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/en/c/news'),
        pixivisionNewsFeedUrl,
      );
      expect(pixivisionNewsFeedTitle, 'pixivision News (English)');
      expect(
        pixivisionFeedUrlFromInput('https://www.pixivision.net/ja/a/123'),
        isNull,
      );
      final result = parseFeed(
        '<rss version="2.0"><channel><title>pixivision</title>'
        '<item><title>Feature</title>'
        '<link>https://www.pixivision.net/ja/a/123</link>'
        '<description><![CDATA[<p>Intro</p>'
        '<img src="https://i.pximg.net/img/1_p0.jpg">]]></description>'
        '</item></channel></rss>',
        feedUrl: pixivisionFeedUrl,
      );
      expect(result.items.single.title, 'Feature');
      expect(result.items.single.link, 'https://www.pixivision.net/ja/a/123');
      expect(result.items.single.imageUrl, contains('pximg'));
    });

    test('bookmarks link resolves to fav query', () {
      final PixivLink? link = parsePixivLink(
        'https://www.pixiv.net/en/users/24986771/bookmarks/artworks',
      );
      expect(link?.kind, 'bookmarks');
      expect(link?.id, 24986771);
      final Link? appLink = const PixivLinkParser().parse(link!.url);
      expect(appLink?.type, LinkType.post);
      expect(appLink?.query?['tags'], 'fav:24986771');
      expect(pixivSearchQuery('fav:24986771').kind, PixivQueryKind.bookmarks);
      expect(pixivSearchQuery('fav:24986771').userId, 24986771);
    });

    test('favourite tags parse public/private and filter bookmarks', () {
      final List<PixivFavouriteTag> tags = pixivFavouriteTagsFromJson({
        'error': false,
        'body': {
          'public': [
            {'tag': 'Furry', 'cnt': '12'},
            {'tag': 'my tag', 'cnt': 3},
          ],
          'private': [
            {'tag': 'Furry', 'cnt': '1'},
            {'tag': 'secret', 'cnt': '2'},
          ],
        },
      });
      expect(tags.map((t) => t.tag), ['Furry', 'my tag', 'secret']);
      expect(tags.first.count, 12);
      expect(tags.last.private, isTrue);
      final PixivSearchQuery query = pixivSearchQuery(
        'fav:4242 ${tags[1].token}',
      );
      expect(query.kind, PixivQueryKind.bookmarks);
      expect(query.bookmarkTag, 'my tag');
      expect(query.bookmarkPrivate, isFalse);
      final PixivSearchQuery private = pixivSearchQuery(
        'fav:4242 ${tags.last.token}',
      );
      expect(private.bookmarkTag, 'secret');
      expect(private.bookmarkPrivate, isTrue);
    });

    test('fanbox creator links convert; paywall stays a note', () async {
      expect(
        fanboxFeedUrlFromInput('https://www.fanbox.cc/@official'),
        'fanbox://creator/official',
      );
      expect(
        fanboxFeedUrlFromInput('https://official.fanbox.cc/posts/1'),
        'fanbox://creator/official',
      );
      expect(
        fanboxFeedUrlFromInput('https://www.fanbox.cc'),
        fanboxHomeFeedUrl,
      );
      expect(fanboxFeedUrlFromInput('https://example.com/@x'), isNull);
      // Per profile (Okami 2026-12-11): URL without scheme,
      // post URL, @creator, and bare creatorId in the card.
      expect(
        fanboxFeedUrlFromInput('fanbox.cc/@official/posts/1'),
        'fanbox://creator/official',
      );
      expect(
        fanboxFeedUrlFromInput('official.fanbox.cc'),
        'fanbox://creator/official',
      );
      expect(fanboxFeedUrlFromInput('@official'), 'fanbox://creator/official');
      expect(fanboxFeedUrlFromInput('official'), isNull);
      expect(
        fanboxCreatorFeedUrlFromInput('official'),
        'fanbox://creator/official',
      );
      expect(
        fanboxCreatorFeedUrlFromInput('https://www.fanbox.cc/@official'),
        'fanbox://creator/official',
      );
      expect(fanboxCreatorFeedUrlFromInput('Mr Russo'), isNull);
      expect(fanboxCreatorFeedUrlFromInput(''), isNull);
      final items = fanboxFeedItemsFromJson({
        'body': {
          'posts': [
            {
              'id': '10',
              'title': 'Free post',
              'creatorId': 'official',
              'feeRequired': 0,
              'excerpt': 'Hello',
              'coverImageUrl': 'https://downloads.fanbox.cc/a.jpg',
              'publishedDatetime': '2026-12-01T00:00:00+09:00',
              'hasAdultContent': false,
            },
            {
              'id': '11',
              'title': 'Paid post',
              'creatorId': 'official',
              'feeRequired': 500,
              'isRestricted': true,
              'hasAdultContent': true,
            },
          ],
        },
      }, creatorId: 'official');
      expect(items.first.link, 'https://www.fanbox.cc/@official/posts/10');
      expect(items.first.summary, 'Hello');
      expect(items.last.summary, contains('Supporters-only'));
      expect(items.last.nsfw, isTrue);
      await expectLater(
        fetchFanboxFeed(fanboxHomeFeedUrl),
        throwsA(isA<FanboxException>()),
      );
    });

    test('fanbox following/recommended/follow HAR', () async {
      Map<String, Object?> creator(String id, bool followed) => {
        'creatorId': id,
        'user': {'userId': '42', 'name': id, 'iconUrl': ''},
        'isFollowed': followed,
        'hasBoothShop': false,
      };
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (o) => o.uri.path == '/creator.listFollowing',
          (o) => _json({
            'body': {
              'creators': [creator('a', true)],
            },
          }),
        ),
        (
          (o) => o.uri.path == '/creator.listRecommended',
          (o) => _json({
            'body': {
              'creators': [creator('b', false)],
            },
          }),
        ),
        (
          (o) => o.uri.host == 'www.fanbox.cc',
          (o) => _html('<script>{"csrfToken":"tok123"}</script>'),
        ),
        ((o) => o.uri.path == '/follow.create', (o) => _json({'body': null})),
        (
          (o) => o.uri.path == '/post.listTagged',
          (o) => _json({
            'body': {
              'items': [
                {
                  'id': '9',
                  'title': 'General post',
                  'creatorId': 'notfollowed',
                  'feeRequired': 0,
                  'publishedDatetime': '2026-12-11T00:00:00+09:00',
                  'tags': ['furry'],
                  'user': {'name': 'NF'},
                },
              ],
            },
          }),
        ),
      ]);
      final Dio dio = Dio()..httpClientAdapter = adapter;
      const headers = {'Cookie': 'PHPSESSID=p; FANBOXSESSID=f'};
      final following = await fetchFanboxFollowing(dio: dio, headers: headers);
      expect(following.single.creatorId, 'a');
      // Signed-in reads go in HAR browser-XHR shape, cookie
      // scoped to FANBOX only (phone 2026-12-11: guest
      // search/recommended loaded, follows/new did not).
      final followingRequest = adapter.requests.firstWhere(
        (o) => o.uri.path == '/creator.listFollowing',
      );
      expect(followingRequest.headers['Cookie'], 'FANBOXSESSID=f');
      expect(followingRequest.headers['sec-fetch-mode'], 'cors');
      expect(followingRequest.headers['User-Agent'], contains('Mozilla'));
      expect(fanboxCreatorUrl('kaboozy'), 'https://www.fanbox.cc/@kaboozy');
      expect(following.single.isFollowed, isTrue);
      final recommended = await fetchFanboxRecommended(
        dio: dio,
        headers: headers,
      );
      expect(recommended.single.creatorId, 'b');
      await followFanboxCreator(recommended.single, dio: dio, headers: headers);
      final follow = adapter.requests.lastWhere(
        (o) => o.uri.path == '/follow.create',
      );
      expect(follow.data, contains('"creatorUserId":"42"'));
      expect(follow.headers['x-csrf-token'], 'tok123');
      expect(follow.headers['Cookie'], 'FANBOXSESSID=f');
      // General post search reaches creators not followed.
      final posts = await searchFanboxPosts(
        'furry',
        dio: dio,
        headers: headers,
      );
      expect(posts.single.title, 'General post');
      expect(posts.single.feedUrl, 'fanbox://tag/furry');
      // No FANBOX cookie: followed list errors honestly.
      await expectLater(
        fetchFanboxFollowing(dio: dio),
        throwsA(isA<FanboxException>()),
      );
      await expectLater(
        followFanboxCreator(recommended.single, dio: dio),
        throwsA(isA<FanboxException>()),
      );
      // A non-HAR body (rejected session) is an honest
      // error, never a silent empty follows list.
      final Dio rejected = Dio()
        ..httpClientAdapter = _FakeAdapter([
          (
            (o) => o.uri.path == '/creator.listFollowing',
            (o) => _json({'error': 'unauthorized'}),
          ),
        ]);
      await expectLater(
        fetchFanboxFollowing(dio: rejected, headers: headers),
        throwsA(isA<FanboxException>()),
      );
      // §123: Dio rejected but the hidden WebView is signed
      // in on FANBOX itself: follows read through it with
      // the same parser; a guest WebView keeps the error.
      final WebsiteDocumentReader? previousReader = websiteDocumentReader;
      addTearDown(() => websiteDocumentReader = previousReader);
      websiteDocumentReader = ({required host, required url}) async =>
          url == 'https://www.fanbox.cc/'
          ? '<meta content="{&quot;isLoggedIn&quot;:true}">'
          : '<pre>{"body":{"creators":[{"creatorId":"wv",'
                '"user":{"userId":"7","name":"WV"},'
                '"isFollowed":true}]}}</pre>';
      final List<FanboxCreator> viaWebView = await fetchFanboxFollowing(
        dio: rejected,
        headers: headers,
      );
      expect(viaWebView.single.creatorId, 'wv');
      websiteDocumentReader = ({required host, required url}) async =>
          '<meta content="{&quot;isLoggedIn&quot;:false}">';
      await expectLater(
        fetchFanboxFollowing(dio: rejected, headers: headers),
        throwsA(isA<FanboxException>()),
      );
      // §137: no stored FANBOXSESSID at all (the exact
      // phone error after reconnecting) still reads
      // through the signed-in hidden WebView.
      websiteDocumentReader = ({required host, required url}) async =>
          url == 'https://www.fanbox.cc/'
          ? '<meta content="{&quot;isLoggedIn&quot;:true}">'
          : '<pre>{"body":{"creators":[{"creatorId":"wv2",'
                '"user":{"userId":"8","name":"WV2"},'
                '"isFollowed":true}]}}</pre>';
      final List<FanboxCreator> noCookie = await fetchFanboxFollowing(
        dio: rejected,
      );
      expect(noCookie.single.creatorId, 'wv2');
      // §137: jars merge across family identities, the
      // FANBOX identity's cookie winning over a stale one
      // on the Pixiv row.
      final Map<String, String>? merged = mergedFanboxSessionHeaders([
        (
          host: 'https://www.pixiv.net',
          headers: {'Cookie': 'FANBOXSESSID=stale; PHPSESSID=p'},
        ),
        (
          host: 'https://www.fanbox.cc',
          headers: {'Cookie': 'FANBOXSESSID=good'},
        ),
        (host: 'https://e621.net', headers: {'Cookie': 'FANBOXSESSID=foreign'}),
      ]);
      expect(merged?['Cookie'], contains('FANBOXSESSID=good'));
      expect(merged?['Cookie'], isNot(contains('stale')));
      expect(merged?['Cookie'], isNot(contains('foreign')));
      // §137: a capture replaces only its own service.
      expect(pixivFamilyServiceSessionCookieNames('fanbox'), {'FANBOXSESSID'});
      expect(
        pixivFamilyServiceSessionCookieNames('pixiv'),
        isNot(contains('FANBOXSESSID')),
      );
      // §182 (phone 2026-12-12): user search worked, post
      // search did not. Dio rejected/empty on listTagged
      // falls back to the signed hidden WebView.
      websiteDocumentReader = ({required host, required url}) async =>
          url == 'https://www.fanbox.cc/'
          ? '<meta content="{&quot;isLoggedIn&quot;:true}">'
          : '<pre>{"body":{"items":[{"id":"77","title":"WV post",'
                '"creatorId":"wv","feeRequired":0,'
                '"publishedDatetime":"2026-12-12T00:00:00+09:00",'
                '"tags":["furry"],"user":{"name":"WV"}}]}}</pre>';
      final Dio postRejected = Dio()
        ..httpClientAdapter = _FakeAdapter([
          (
            (o) => o.uri.path == '/post.listTagged',
            (o) => _json({'error': 'unauthorized'}, status: 401),
          ),
        ]);
      final wvPosts = await searchFanboxPosts(
        'furry',
        dio: postRejected,
        headers: headers,
      );
      expect(wvPosts.single.title, 'WV post');
      final Dio postEmpty = Dio()
        ..httpClientAdapter = _FakeAdapter([
          (
            (o) => o.uri.path == '/post.listTagged',
            (o) => _json({
              'body': {'items': <Object?>[], 'count': 0},
            }),
          ),
        ]);
      final wvPosts2 = await searchFanboxPosts(
        'furry',
        dio: postEmpty,
        headers: headers,
      );
      expect(wvPosts2.single.title, 'WV post');
      // §304 (HAR 2026-12-13 fanbox-followed/recomended):
      // signed reads fetch as the site's own XHR from
      // www.fanbox.cc, never a top-level navigation to
      // api.fanbox.cc. Dio rejected + fetcher signed in
      // serves Follows and New (post.listHome).
      final WebsiteJsonFetcher? previousFetcher = websiteJsonFetcher;
      addTearDown(() => websiteJsonFetcher = previousFetcher);
      final List<({String pageUrl, String url})> fetches = [];
      websiteJsonFetcher =
          ({required pageUrl, required url, headers = const {}}) async {
            fetches.add((pageUrl: pageUrl, url: url));
            return url.contains('listFollowing')
                ? '{"body":{"creators":[{"creatorId":"har",'
                      '"user":{"userId":"9","name":"HAR"},'
                      '"isFollowed":true}]}}'
                : '{"body":{"items":[{"id":"5","title":"Home post",'
                      '"creatorId":"har","feeRequired":0,'
                      '"publishedDatetime":"2026-12-13T00:00:00+09:00",'
                      '"tags":[],"user":{"name":"HAR"}}],'
                      '"nextUrl":""}}';
          };
      final List<FanboxCreator> harFollowing = await fetchFanboxFollowing(
        dio: rejected,
        headers: headers,
      );
      expect(harFollowing.single.creatorId, 'har');
      expect(fetches.last.pageUrl, 'https://www.fanbox.cc/');
      expect(fetches.last.url, 'https://api.fanbox.cc/creator.listFollowing');
      final Dio homeRejected = Dio()
        ..httpClientAdapter = _FakeAdapter([
          (
            (o) => o.uri.path == '/post.listHome',
            (o) => _json({'error': 'unauthorized'}, status: 401),
          ),
        ]);
      final harHome = await fetchFanboxFeed(
        fanboxHomeFeedUrl,
        dio: homeRejected,
        headers: headers,
      );
      expect(harHome.single.title, 'Home post');
      expect(fetches.last.pageUrl, 'https://www.fanbox.cc/');
      expect(fetches.last.url, 'https://api.fanbox.cc/post.listHome?limit=10');
      websiteJsonFetcher = null;
    });

    test('fanbox §312 write uses live WebView session', () async {
      // Phone 2026-12-13: New loaded (§304 WebView XHR)
      // and FANBOX was connected via Edit Pixiv → FANBOX,
      // but like said connect the session because writes
      // only accepted FANBOXSESSID in saved headers.
      final WebsiteJsonPoster? previousPoster = websiteJsonPoster;
      addTearDown(() => websiteJsonPoster = previousPoster);
      final List<
        ({String pageUrl, String url, String body, bool csrfTokenFromPage})
      >
      posts = [];
      websiteJsonPoster =
          ({
            required pageUrl,
            required url,
            required body,
            csrfTokenFromPage = false,
            Map<String, String> headers = const {},
          }) async {
            posts.add((
              pageUrl: pageUrl,
              url: url,
              body: body,
              csrfTokenFromPage: csrfTokenFromPage,
            ));
            return '{"body":null}';
          };
      await likeFanboxPost('13015662');
      expect(posts.single.pageUrl, 'https://www.fanbox.cc/');
      expect(posts.single.url, 'https://api.fanbox.cc/post.likePost');
      expect(posts.single.body, '{"postId":"13015662"}');
      expect(posts.single.csrfTokenFromPage, isTrue);
      await followFanboxCreator(
        const FanboxCreator(creatorId: 'a', userId: '42', name: 'A'),
      );
      expect(posts.last.url, 'https://api.fanbox.cc/follow.create');
      expect(posts.last.body, '{"creatorUserId":"42"}');

      // Live session rejected + no saved cookie: typed
      // session error so the UI can attach Sign in.
      websiteJsonPoster =
          ({
            required pageUrl,
            required url,
            required body,
            csrfTokenFromPage = false,
            Map<String, String> headers = const {},
          }) async => throw UnsupportedError('status:401');
      await expectLater(
        likeFanboxPost('13015662'),
        throwsA(isA<FanboxSessionException>()),
      );

      // Live write unavailable but saved cookie present:
      // Dio fallback still sends HAR shape + CSRF.
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (o) => o.uri.host == 'www.fanbox.cc',
          (o) => _html('<script>{"csrfToken":"tok312"}</script>'),
        ),
        ((o) => o.uri.path == '/post.likePost', (o) => _json({'body': null})),
      ]);
      await likeFanboxPost(
        '13015662',
        dio: Dio()..httpClientAdapter = adapter,
        headers: const {'Cookie': 'PHPSESSID=p; FANBOXSESSID=f'},
      );
      final like = adapter.requests.lastWhere(
        (o) => o.uri.path == '/post.likePost',
      );
      expect(like.headers['Cookie'], 'FANBOXSESSID=f');
      expect(like.headers['x-csrf-token'], 'tok312');

      // Neither live poster nor saved cookie: session error.
      websiteJsonPoster = null;
      await expectLater(
        likeFanboxPost('13015662'),
        throwsA(isA<FanboxSessionException>()),
      );
    });

    test('fanbox HAR: home/search/profile/post/like', () async {
      Map<String, Object?> post(String id, String creator) => {
        'id': id,
        'title': 'Post $id',
        'creatorId': creator,
        'feeRequired': 0,
        'excerpt': 'Excerpt $id',
        'cover': {
          'type': 'cover_image',
          'url': 'https://pixiv.pximg.net/c.jpg',
        },
        'tags': ['furry'],
        'user': {'userId': '1', 'name': 'Creator', 'iconUrl': ''},
        'publishedDatetime': '2026-12-01T00:00:00+09:00',
        'hasAdultContent': false,
        'isRestricted': false,
      };
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (o) =>
              o.uri.path == '/post.listHome' &&
              o.uri.queryParameters['maxId'] == null,
          (o) => _json({
            'body': {
              'items': [post('1', 'a')],
              'nextUrl':
                  'https://api.fanbox.cc/post.listHome?maxPublishedDatetime=2026-12-01%2000%3A00%3A00&maxId=1&limit=10',
            },
          }),
        ),
        (
          (o) => o.uri.path == '/post.listHome',
          (o) => _json({
            'body': {
              'items': [post('2', 'b')],
              'nextUrl': null,
            },
          }),
        ),
        (
          (o) => o.uri.path == '/creator.search',
          (o) => _json({
            'body': {
              'creators': [
                {
                  'creatorId': 'a',
                  'user': {'userId': '1', 'name': 'A', 'iconUrl': ''},
                  'hasBoothShop': true,
                },
              ],
              'count': 1,
              'nextPage': null,
            },
          }),
        ),
        (
          (o) => o.uri.path == '/tag.search',
          (o) => _json({
            'body': [
              {'value': 'furry', 'count': 245},
            ],
          }),
        ),
        (
          (o) => o.uri.path == '/creator.get',
          (o) => _json({
            'body': {
              'creatorId': 'a',
              'user': {'userId': '1', 'name': 'A', 'iconUrl': ''},
              'description': 'Hi',
              'hasBoothShop': true,
              'profileLinks': [],
            },
          }),
        ),
        (
          (o) => o.uri.path == '/plan.listCreator',
          (o) => _json({
            'body': {
              'plans': [
                {'title': 'Basic', 'fee': 500, 'description': 'Plan'},
              ],
            },
          }),
        ),
        (
          (o) => o.uri.host == 'api.booth.pm',
          (o) => _json({
            'error': false,
            'body': {
              'url': 'https://a.booth.pm/',
              'items': [
                {
                  'name': 'Item',
                  'url': 'https://a.booth.pm/items/9',
                  'image': 'https://booth.pximg.net/i.png',
                  'price_str': '¥500',
                  'adult': false,
                },
              ],
            },
          }),
        ),
        (
          (o) => o.uri.path == '/post.info',
          (o) => _json({
            'body': {
              'post': {
                ...post('1', 'a'),
                'type': 'article',
                'coverImageUrl': 'https://pixiv.pximg.net/c.jpg',
                'body': {
                  'blocks': [
                    {'type': 'p', 'text': 'Hello <b>'},
                    {'type': 'image', 'imageId': 'im1'},
                  ],
                  'imageMap': {
                    'im1': {
                      'originalUrl': 'https://downloads.fanbox.cc/im1.png',
                    },
                  },
                  'fileMap': {},
                  'embedMap': {},
                  'urlEmbedMap': {},
                },
              },
            },
          }),
        ),
        (
          (o) => o.uri.host == 'www.fanbox.cc',
          (o) => _html('<script>{"csrfToken":"tok123"}</script>'),
        ),
        ((o) => o.uri.path == '/post.likePost', (o) => _json({'body': null})),
      ]);
      final Dio dio = Dio()..httpClientAdapter = adapter;
      const headers = {'Cookie': 'PHPSESSID=p; FANBOXSESSID=f'};
      final home = await fetchFanboxFeed(
        fanboxHomeFeedUrl,
        dio: dio,
        headers: headers,
      );
      expect(home.map((e) => e.title), ['Post 1', 'Post 2']);
      expect(home.first.imageUrl, 'https://pixiv.pximg.net/c.jpg');
      expect(home.first.tags, ['furry']);
      final search = await searchFanbox('furry', dio: dio, headers: headers);
      expect(search.creators.single.creatorId, 'a');
      expect(search.tags.single.count, 245);
      final profile = await fetchFanboxCreatorProfile(
        'a',
        dio: dio,
        headers: headers,
      );
      expect(profile.plans.single.fee, 500);
      expect(profile.shopItems.single.url, 'https://booth.pm/en/items/9');
      final full = await fetchFanboxPost('1', dio: dio, headers: headers);
      expect(full.content, contains('Hello &lt;b&gt;'));
      expect(full.content, contains('downloads.fanbox.cc/im1.png'));
      expect(fanboxPostIdFromLink(full.link), '1');
      await likeFanboxPost('1', dio: dio, headers: headers);
      final like = adapter.requests.lastWhere(
        (o) => o.uri.path == '/post.likePost',
      );
      expect(like.headers['x-csrf-token'], 'tok123');
      expect(like.headers['Cookie'], 'FANBOXSESSID=f');
      // No session: home errors honestly, no separate login.
      await expectLater(
        fetchFanboxFeed(fanboxHomeFeedUrl, dio: dio),
        throwsA(isA<FanboxException>()),
      );
    });

    test('fanbox HAR: home/search/profile/post/like', () async {
      Map<String, Object?> post(String id, String creator) => {
        'id': id,
        'title': 'Post $id',
        'creatorId': creator,
        'feeRequired': 0,
        'excerpt': 'Excerpt $id',
        'cover': {
          'type': 'cover_image',
          'url': 'https://pixiv.pximg.net/c.jpg',
        },
        'tags': ['furry'],
        'user': {'userId': '1', 'name': 'Creator', 'iconUrl': ''},
        'publishedDatetime': '2026-12-01T00:00:00+09:00',
        'hasAdultContent': false,
        'isRestricted': false,
      };
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (o) =>
              o.uri.path == '/post.listHome' &&
              o.uri.queryParameters['maxId'] == null,
          (o) => _json({
            'body': {
              'items': [post('1', 'a')],
              'nextUrl':
                  'https://api.fanbox.cc/post.listHome?maxPublishedDatetime=2026-12-01%2000%3A00%3A00&maxId=1&limit=10',
            },
          }),
        ),
        (
          (o) => o.uri.path == '/post.listHome',
          (o) => _json({
            'body': {
              'items': [post('2', 'b')],
              'nextUrl': null,
            },
          }),
        ),
        (
          (o) => o.uri.path == '/creator.search',
          (o) => _json({
            'body': {
              'creators': [
                {
                  'creatorId': 'a',
                  'user': {'userId': '1', 'name': 'A', 'iconUrl': ''},
                  'hasBoothShop': true,
                },
              ],
              'count': 1,
              'nextPage': null,
            },
          }),
        ),
        (
          (o) => o.uri.path == '/tag.search',
          (o) => _json({
            'body': [
              {'value': 'furry', 'count': 245},
            ],
          }),
        ),
        (
          (o) => o.uri.path == '/creator.get',
          (o) => _json({
            'body': {
              'creatorId': 'a',
              'user': {'userId': '1', 'name': 'A', 'iconUrl': ''},
              'description': 'Hi',
              'hasBoothShop': true,
              'profileLinks': [],
            },
          }),
        ),
        (
          (o) => o.uri.path == '/plan.listCreator',
          (o) => _json({
            'body': {
              'plans': [
                {'title': 'Basic', 'fee': 500, 'description': 'Plan'},
              ],
            },
          }),
        ),
        (
          (o) => o.uri.host == 'api.booth.pm',
          (o) => _json({
            'error': false,
            'body': {
              'url': 'https://a.booth.pm/',
              'items': [
                {
                  'name': 'Item',
                  'url': 'https://a.booth.pm/items/9',
                  'image': 'https://booth.pximg.net/i.png',
                  'price_str': '¥500',
                  'adult': false,
                },
              ],
            },
          }),
        ),
        (
          (o) => o.uri.path == '/post.info',
          (o) => _json({
            'body': {
              'post': {
                ...post('1', 'a'),
                'type': 'article',
                'coverImageUrl': 'https://pixiv.pximg.net/c.jpg',
                'body': {
                  'blocks': [
                    {'type': 'p', 'text': 'Hello <b>'},
                    {'type': 'image', 'imageId': 'im1'},
                  ],
                  'imageMap': {
                    'im1': {
                      'originalUrl': 'https://downloads.fanbox.cc/im1.png',
                    },
                  },
                  'fileMap': {},
                  'embedMap': {},
                  'urlEmbedMap': {},
                },
              },
            },
          }),
        ),
        (
          (o) => o.uri.host == 'www.fanbox.cc',
          (o) => _html('<script>{"csrfToken":"tok123"}</script>'),
        ),
        ((o) => o.uri.path == '/post.likePost', (o) => _json({'body': null})),
      ]);
      final Dio dio = Dio()..httpClientAdapter = adapter;
      const headers = {'Cookie': 'PHPSESSID=p; FANBOXSESSID=f'};
      final home = await fetchFanboxFeed(
        fanboxHomeFeedUrl,
        dio: dio,
        headers: headers,
      );
      expect(home.map((e) => e.title), ['Post 1', 'Post 2']);
      expect(home.first.imageUrl, 'https://pixiv.pximg.net/c.jpg');
      expect(home.first.tags, ['furry']);
      final search = await searchFanbox('furry', dio: dio, headers: headers);
      expect(search.creators.single.creatorId, 'a');
      expect(search.tags.single.count, 245);
      final profile = await fetchFanboxCreatorProfile(
        'a',
        dio: dio,
        headers: headers,
      );
      expect(profile.plans.single.fee, 500);
      expect(profile.shopItems.single.url, 'https://booth.pm/en/items/9');
      final full = await fetchFanboxPost('1', dio: dio, headers: headers);
      expect(full.content, contains('Hello &lt;b&gt;'));
      expect(full.content, contains('downloads.fanbox.cc/im1.png'));
      expect(fanboxPostIdFromLink(full.link), '1');
      await likeFanboxPost('1', dio: dio, headers: headers);
      final like = adapter.requests.lastWhere(
        (o) => o.uri.path == '/post.likePost',
      );
      expect(like.headers['x-csrf-token'], 'tok123');
      expect(like.headers['Cookie'], 'FANBOXSESSID=f');
      // No session: home errors honestly, no separate login.
      await expectLater(
        fetchFanboxFeed(fanboxHomeFeedUrl, dio: dio),
        throwsA(isA<FanboxException>()),
      );
    });

    test('fanbox restricted post still interpreted content', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (o) => o.uri.path == '/post.info',
          (o) => _json({
            'body': {
              'post': {
                'id': '9',
                'title': 'Locked',
                'creatorId': 'a',
                'feeRequired': 500,
                'isRestricted': true,
                'excerpt': 'Public excerpt',
                'cover': {'url': 'https://pixiv.pximg.net/c.jpg'},
                'user': {'name': 'Creator'},
                'body': null,
              },
            },
          }),
        ),
      ]);
      final Dio dio = Dio()..httpClientAdapter = adapter;
      final full = await fetchFanboxPost('9', dio: dio);
      // Never null content: reader would webview fanbox.cc.
      expect(full.content, contains('Public excerpt'));
      expect(full.content, contains('Supporters-only'));
      expect(full.content, contains('pixiv.pximg.net/c.jpg'));
    });

    test('Pixiv family shares one session, cookies per host', () {
      const headers = {
        'Cookie':
            'PHPSESSID=4242_token; FANBOXSESSID=fan; '
            '_plaza_session_nktz7u=booth; cf_clearance=cf; '
            'fanbox_analytics=foreign; booth_pref=foreign',
      };
      expect(isPixivFamilyHost('www.fanbox.cc'), isTrue);
      expect(isPixivFamilyHost('shop.booth.pm'), isTrue);
      expect(isPixivFamilyHost('www.pixivision.net'), isTrue);
      expect(isPixivFamilyHost('example.com'), isFalse);
      // Each cookie only travels to its own host.
      expect(
        pixivFamilyCookieHeader(headers, 'www.pixiv.net'),
        'PHPSESSID=4242_token; cf_clearance=cf',
      );
      expect(
        pixivFamilyCookieHeader(headers, 'api.fanbox.cc'),
        'FANBOXSESSID=fan',
      );
      expect(
        pixivFamilyCookieHeader(headers, 'booth.pm'),
        '_plaza_session_nktz7u=booth',
      );
      expect(pixivFamilyCookieHeader(headers, 'www.pixivision.net'), isNull);
      expect(pixivFamilyCookieHeader(headers, 'i.pximg.net'), isNull);
      expect(hasPixivFamilySession(headers, 'fanbox.cc'), isTrue);
      expect(hasPixivFamilySession(const {}, 'fanbox.cc'), isFalse);
    });

    test('stacc feed without session errors honestly', () async {
      await expectLater(
        fetchPixivFeed(headers: const {}),
        throwsA(isA<PixivException>()),
      );
    });

    // Okami 2026-12-11: every stacc card said "bot check,
    // sign in" although a session was saved — Feeds used a
    // bare Dio. The fetch now retries without the Cloudflare
    // transport cookies (Gallery's strip-and-retry), Everyone
    // may fall back to guest, and the error names the saved
    // session instead of asking for a sign-in.
    const String staccShell =
        '<script>unify_token: "tok", max_sid: 999</script>'
        '<input name="tt" value="ttv">';
    Map<String, dynamic> staccJson() => {
      'stacc': {
        'timeline': {
          '100': {'class': 'status', 'id': '7'},
        },
        'status': {
          '7': {
            'id': '7',
            'type': 'add_illust',
            'post_user': '4242',
            'ref_illust': '123456789',
            'post_date': '2026-01-02 03:04:05',
          },
        },
        'illust': {
          '123456789': {
            'id': '123456789',
            'title': 'Moonlit wolf',
            'url': {'240': thumb},
          },
        },
        'user': {
          '4242': {'id': '4242', 'name': 'Artist'},
        },
      },
    };

    test('stacc challenged signed read retries without transport', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              '${options.headers['Cookie'] ?? ''}'.contains('cf_clearance'),
          (_) => _html('Just a moment...', status: 403),
        ),
        (
          (options) => options.uri.path.endsWith('.json'),
          (_) => _json(staccJson()),
        ),
        ((options) => true, (_) => _html(staccShell)),
      ]);
      final items = await fetchPixivFeed(
        headers: const {
          'Cookie': 'PHPSESSID=4242_token; cf_clearance=abc',
          'X-Philomena-User-Agent': 'BrowserUA',
        },
        dio: _dio(adapter),
      );
      expect(items.single.title, 'Moonlit wolf');
      final RequestOptions retry = adapter.requests[1];
      expect('${retry.headers['Cookie']}', contains('PHPSESSID=4242_token'));
      expect('${retry.headers['Cookie']}', isNot(contains('cf_clearance')));
      expect(retry.headers['User-Agent'], 'BrowserUA');
      expect(retry.headers['sec-fetch-mode'], 'navigate');
      expect(retry.extra['pixivNoGuestFallback'], isTrue);
      // HAR shape (pixiv-feeds.har 2026-12-11): the activity
      // JSON is an XHR from the stacc page itself.
      final RequestOptions json = adapter.requests.last;
      expect(json.uri.path, endsWith('.json'));
      expect(json.headers['X-Requested-With'], 'XMLHttpRequest');
      expect(json.headers['Referer'], 'https://www.pixiv.net/stacc?mode=unify');
      expect(
        json.headers['Accept'],
        'application/json, text/javascript, */*; q=0.01',
      );
      expect(json.headers['sec-fetch-site'], 'same-origin');
    });

    test(
      'stacc Everyone falls back to guest when signed is challenged',
      () async {
        final _FakeAdapter adapter = _FakeAdapter([
          (
            (options) =>
                '${options.headers['Cookie'] ?? ''}'.contains('PHPSESSID'),
            (_) => _html('Just a moment...', status: 403),
          ),
          (
            (options) => options.uri.path.endsWith('.json'),
            (_) => _json(staccJson()),
          ),
          ((options) => true, (_) => _html(staccShell)),
        ]);
        final items = await fetchPixivFeed(
          headers: const {'Cookie': 'PHPSESSID=4242_token'},
          dio: _dio(adapter),
          variant: pixivFeedVariants[2],
        );
        expect(items.single.title, 'Moonlit wolf');
        expect(adapter.requests[1].headers['Cookie'], isNull);
      },
    );

    test('stacc Mine retries session-only past harvested cookies', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          // §65: device_token never travels to pixiv.net at
          // all; the challenged first try carries session +
          // transport, the retry is session-only.
          (options) =>
              '${options.headers['Cookie'] ?? ''}'.contains('cf_clearance'),
          (_) => _html('Just a moment...', status: 403),
        ),
        (
          (options) => options.uri.path.endsWith('.json'),
          (_) => _json(staccJson()),
        ),
        ((options) => true, (_) => _html(staccShell)),
      ]);
      final items = await fetchPixivFeed(
        headers: const {
          'Cookie':
              'PHPSESSID=4242_token; cf_clearance=abc; device_token=stale',
        },
        dio: _dio(adapter),
        variant: pixivFeedVariants[3],
      );
      expect(items.single.title, 'Moonlit wolf');
      // session+transport -> session-only, never guest
      // for Mine; harvested device_token never sent.
      expect(
        adapter.requests.map((r) => '${r.headers['Cookie']}'),
        contains('PHPSESSID=4242_token'),
      );
      expect(
        adapter.requests.every(
          (r) =>
              '${r.headers['Cookie']}'.contains('PHPSESSID') &&
              !'${r.headers['Cookie']}'.contains('device_token'),
        ),
        isTrue,
      );
      expect(
        adapter.requests.first.headers['User-Agent'],
        browserUserAgentForPlatform,
      );
    });

    test('stacc Dio challenge resolves via WebView reader', () async {
      // Phone 2026-12-12: feed bot check with saved session
      // after §64/§65 while Gallery works. Hidden WebView
      // holds the captured session; parse its activity.
      final _FakeAdapter adapter = _FakeAdapter([
        ((options) => true, (_) => _html('Just a moment...', status: 403)),
      ]);
      final WebsiteDocumentReader? previous = websiteDocumentReader;
      websiteDocumentReader = ({required host, required url}) async {
        if (url.contains('.json')) {
          return '<html><body><pre>{&quot;stacc&quot;:{'
              '&quot;timeline&quot;:{&quot;9&quot;:{&quot;id&quot;:1}},'
              '&quot;status&quot;:{&quot;1&quot;:{&quot;type&quot;:'
              '&quot;add_illust&quot;,&quot;ref_illust&quot;:77,'
              '&quot;post_user&quot;:5}},'
              '&quot;illust&quot;:{&quot;77&quot;:{&quot;title&quot;:'
              '&quot;Web feed&quot;}},'
              '&quot;user&quot;:{&quot;5&quot;:{&quot;name&quot;:'
              '&quot;Artist&quot;}}}}'
              '</pre></body></html>';
        }
        return '<html><body><script>unify_token="tok";'
            'max_sid=9;</script>'
            '<input name="tt" value="ttv"></body></html>';
      };
      addTearDown(() => websiteDocumentReader = previous);
      final items = await fetchPixivFeed(
        headers: const {'Cookie': 'PHPSESSID=4242_token'},
        dio: _dio(adapter),
        variant: pixivFeedVariants[1],
      );
      expect(items.map((i) => i.title), ['Web feed']);
    });

    test('stacc personal challenge names the saved session', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        ((options) => true, (_) => _html('Just a moment...', status: 403)),
      ]);
      await expectLater(
        fetchPixivFeed(
          headers: const {'Cookie': 'PHPSESSID=4242_token'},
          dio: _dio(adapter),
          variant: pixivFeedVariants[1],
        ),
        throwsA(
          isA<PixivChallengeException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('saved session'),
              isNot(contains('so the app carries your session')),
            ),
          ),
        ),
      );
      // Personal variants never retry as guest.
      expect(adapter.requests.length, 1);
    });
  });

  test('family gate deadline unblocks the queue (§151)', () async {
    final Completer<void> hung = Completer<void>();
    await expectLater(
      pixivFamilyGate(
        () => hung.future,
        timeout: const Duration(milliseconds: 50),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(
      await pixivFamilyGate(
        () async => 42,
        timeout: const Duration(seconds: 5),
      ),
      42,
    );
    hung.complete();
  });
}

Dio _dio(_FakeAdapter adapter) {
  final Dio dio = Dio(BaseOptions(baseUrl: pixivBaseUrl));
  dio.httpClientAdapter = adapter;
  return dio;
}

ResponseBody _json(Map<String, dynamic> body, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

ResponseBody _html(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final List<
    (
      bool Function(RequestOptions options),
      ResponseBody Function(RequestOptions options),
    )
  >
  handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final handler in handlers) {
      if (handler.$1(options)) return handler.$2(options);
    }
    return _json({'error': true, 'message': 'no fake'}, status: 404);
  }

  @override
  void close({bool force = false}) {}
}
