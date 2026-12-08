import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/contact.dart';
import 'package:e1547/studio/data/links.dart';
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

    test('ugoira detail is an honest poster frame', () {
      final Post post = pixivPostFromDetail(detail(illustType: 2))!;
      expect(post.file, contains('_p0.png'));
      expect(
        post.description,
        contains('Ugoira (animated) — showing the poster frame.'),
      );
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

  group('query translation', () {
    test('empty and order:rank are ranking', () {
      expect(pixivSearchQuery('').kind, PixivQueryKind.ranking);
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

    test('synthetic page ids round-trip only above the threshold', () {
      expect(pixivPagePostId(123456789, 0), 123456789);
      expect(pixivDecodePagePostId(123456789), isNull);
      expect(pixivDecodePagePostId(pixivPagePostId(123456789, 2)), (
        illustId: 123456789,
        page: 2,
      ));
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

  group('post and user clients', () {
    PostClient postClient(
      _FakeAdapter adapter, {
      bool signedIn = false,
      bool usernameWithoutSession = false,
    }) {
      final Dio dio = _dio(adapter);
      final Identity identity = Identity(
        id: 1,
        host: 'https://www.pixiv.net',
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

    UserClient userClient(_FakeAdapter adapter) {
      final Dio dio = _dio(adapter);
      return UserClient(
        dio: dio,
        identity: const Identity(
          id: 1,
          host: 'https://www.pixiv.net',
          username: null,
          headers: null,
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
      expect(request.headers['Referer'], 'https://www.pixiv.net/');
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
      final List<Post> posts = await postClient(adapter).page();
      expect(posts.single.id, 8);
      expect(adapter.requests.single.uri.queryParameters['p'], '1');
    });

    test('author works paginate ids newest first with ids[]', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path.endsWith('/profile/top'),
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
        expect(adapter.requests.single.uri.queryParameters['offset'], '48');
        expect(adapter.requests.single.uri.queryParameters['limit'], '48');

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
      expect(writes.first.headers['Referer'], 'https://www.pixiv.net/');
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
      await expectLater(
        client.getByName(name: 'Artist Name'),
        throwsA(isA<UnsupportedError>()),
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
