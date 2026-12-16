import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/data/link.dart';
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

/// WildDream Art Gallery tests (guest + website session).
///
/// Fixtures in `test/post/data/fixtures/wilddream/` are HTML
/// constructed from the research report's live-extracted
/// pages (2026-12-06/07): the keyword search list, vilani's
/// gallery, and the `/Art/view/47320` detail (alt-text tags,
/// labelled fields).
void main() {
  setUpAll(initializeTestApp);
  setUp(wildDreamResetPreferredHost);

  String loadHtml(String name) =>
      File('test/post/data/fixtures/wilddream/$name').readAsStringSync();

  group('list parsing', () {
    test('maps the search page, deduped, preview as file', () {
      final result = wildDreamListPageFromHtml(loadHtml('search-furry.html'));
      expect(result.posts.map((post) => post.id), [47320, 47145]);
      expect(result.hasNextPage, isFalse);
      final Post post = result.posts.first;
      expect(
        post.preview,
        'https://static.zjuapa.com/Public/uploads/artwork/13397/thumb/47320.webp',
      );
      expect(
        post.file,
        'https://static.zjuapa.com/Public/uploads/artwork/13397/preview/47320.webp',
      );
      expect(post.sample, post.file);
      expect(post.ext, 'webp');
      expect(post.rating, Rating.s);
      expect(post.description, 'Amarillo in the big 26');
      expect(post.uploaderId, 13397);
      expect(post.uploaderName, 'MockeryLloyd');
      expect(post.tags, {'general': <String>[]});
      expect(post.sources.first, 'https://www.wilddream.net/Art/view/47320');
      expect(isWildDreamPartialPost(post), isTrue);
      expect(result.posts[1].uploaderName, '白猫佩德罗');
      expect(result.posts[1].uploaderId, 29450);
    });

    test('maps the artist gallery', () {
      final result = wildDreamListPageFromHtml(loadHtml('gallery-vilani.html'));
      expect(result.posts.map((post) => post.id), [12049, 16256, 12170]);
      expect(result.posts.first.uploaderName, 'vilani');
      expect(result.posts.first.uploaderId, 2831);
    });

    test('empty result page is honest, wall page throws', () {
      const String empty =
          '<html><body><h1>Welcome to WildDream Art!</h1> '
          '<p>Serving 37866 posts by 29652 users</p></body></html>';
      expect(wildDreamListPageFromHtml(empty).posts, isEmpty);
      expect(
        () => wildDreamListPageFromHtml(
          '<html><body>Just a moment... Cloudflare captcha</body></html>',
        ),
        throwsA(isA<WildDreamException>()),
      );
      expect(wildDreamHtmlLooksUsable(empty), isTrue);
      expect(wildDreamHtmlLooksUsable(''), isFalse);
    });

    test('pagination link and favorites marking are honest', () {
      final String page = loadHtml('search-furry.html').replaceFirst(
        '</body>',
        '<ul class="pagination"><li class="active">'
            '<a href="/art/index/index?sort=newest&page=1">1</a></li>'
            '<li><a href="/art/index/index?sort=newest&page=2">2</a></li>'
            '<li><a href="/art/index/index?sort=newest&page=2">'
            'Next page &rarr;</a></li></ul></body>',
      );
      expect(wildDreamListPageFromHtml(page).hasNextPage, isTrue);
      expect(wildDreamListPageFromHtml(page, page: 2).hasNextPage, isFalse);
      final result = wildDreamListPageFromHtml(page, favorites: true);
      expect(result.posts.every((post) => post.isFavorited), isTrue);
      expect(
        wildDreamListPageFromHtml(
          page,
        ).posts.every((post) => !post.isFavorited),
        isTrue,
      );
    });

    test('alt text splits title, author and raw tags', () {
      final alt = wildDreamParseAlt(
        '安哥拉独立日 by 白猫佩德罗, Cat, Furry, Turkish angora, 猫, 白猫',
      );
      expect(alt.title, '安哥拉独立日');
      expect(alt.author, '白猫佩德罗');
      expect(alt.tags, ['Cat', 'Furry', 'Turkish angora', '猫', '白猫']);
      expect(wildDreamParseAlt('Gay Flag by vilani').tags, isEmpty);
    });
  });

  group('detail parsing', () {
    test('maps the captured detail page', () {
      final Post post = wildDreamPostFromDetailHtml(
        loadHtml('detail-47320.html'),
        id: 47320,
      );
      expect(post.id, 47320);
      expect(
        post.file,
        'https://static.zjuapa.com/Public/uploads/artwork/13397/preview/47320.webp',
      );
      expect(
        post.preview,
        'https://static.zjuapa.com/Public/uploads/artwork/13397/thumb/47320.webp',
      );
      expect(post.rating, Rating.s);
      expect(post.uploaderName, 'MockeryLloyd');
      expect(post.uploaderId, 13397);
      expect(post.favCount, 0);
      expect(post.score, 0);
      expect(post.commentCount, 0);
      // Publish Time 2026-11-23 12:47 treated as UTC+8.
      expect(post.createdAt, DateTime.utc(2026, 11, 23, 4, 47));
      expect(post.description, contains('Amarillo in the big 26'));
      expect(post.description, contains('genuinely realized'));
      expect(post.tags['general'], contains('furry'));
      expect(post.tags['general'], contains('yearofthehorse2026'));
      expect(post.sources.first, 'https://www.wilddream.net/Art/view/47320');
      expect(isWildDreamPartialPost(post), isFalse);
    });

    test('non-General rating is q, fav count is score', () {
      final String html = loadHtml('detail-47320.html')
          .replaceAll(
            'Rating：General - Intended for all ages.',
            'Rating：Mild - slight bloody scenes.',
          )
          .replaceAll(
            '0 user (users) favorited this work',
            '7 users favorited this work',
          );
      final Post post = wildDreamPostFromDetailHtml(html, id: 47320);
      expect(post.rating, Rating.q);
      expect(post.favCount, 7);
      expect(post.score, 7);
      expect(wildDreamRatingFromLabel('General - all ages'), Rating.s);
      expect(wildDreamRatingFromLabel(null), Rating.s);
    });

    test('detail merges onto the cached list card', () {
      final Post listPost = wildDreamListPageFromHtml(
        loadHtml('search-furry.html'),
      ).posts.first;
      final Post post = wildDreamPostFromDetailHtml(
        loadHtml('detail-47320.html'),
        id: 47320,
        listPost: listPost,
      );
      expect(post.preview, listPost.preview);
      expect(post.tags['general'], isNotEmpty);
    });

    test('favorite button element proves isFavorited, script does not', () {
      final String base = loadHtml('detail-47320.html');
      // The toggle JS always carries the string; no button,
      // no favorite.
      final String scriptOnly = base.replaceFirst(
        '</body>',
        '<script>innerHTML = "Favorited already"; '
            'setAttribute("onclick","unfav(1)");</script></body>',
      );
      expect(
        wildDreamPostFromDetailHtml(scriptOnly, id: 47320).isFavorited,
        isFalse,
      );
      final String favorited = base.replaceFirst(
        '</body>',
        '<button type="button" class="btn btn-success" '
            ' id="favbutton_md" onclick="unfav(\'md\');">'
            '<span class="glyphicon glyphicon-star"></span> '
            'Favorited already</button></body>',
      );
      expect(
        wildDreamPostFromDetailHtml(favorited, id: 47320).isFavorited,
        isTrue,
      );
      final String notFavorited = base.replaceFirst(
        '</body>',
        '<button type="button" class="btn btn-default" '
            ' id="favbutton_md" onclick="fav(\'md\');">'
            '<span class="glyphicon glyphicon-star-empty"></span> '
            'Favorite</button></body>',
      );
      expect(
        wildDreamPostFromDetailHtml(notFavorited, id: 47320).isFavorited,
        isFalse,
      );
    });

    test('hash title and site tagline are not the description', () {
      // Phone 2026-12-11, post 47502: the detail served its
      // file hash as title and the site tagline as body.
      final String html = loadHtml('detail-47320.html')
          .replaceAll(
            'Amarillo in the big 26 by MockeryLloyd',
            'A15D5668641D6D039C74EC872CFF7E2C by hobgixsxad',
          )
          .replaceAll(
            '<h1>Amarillo in the big 26</h1>',
            '<h1>A15D5668641D6D039C74EC872CFF7E2C</h1>',
          )
          .replaceAll(
            RegExp(r'genuinely realized[^<]*'),
            'An original art site and communication platform '
            'about animal, anthro and fantasy creature '
            'for all ages',
          );
      final Post post = wildDreamPostFromDetailHtml(html, id: 47320);
      expect(post.description, isNot(contains('A15D5668')));
      expect(post.description, isNot(contains('original art site')));
      expect(post.description, 'WildDream artwork 47320');
    });

    test('a wall page is a readable error', () {
      expect(
        () => wildDreamPostFromDetailHtml(
          '<html><body>Access denied</body></html>',
          id: 1,
        ),
        throwsA(isA<WildDreamException>()),
      );
    });
  });

  group('shared helpers', () {
    test('host, links and URLs normalize to canonical www', () {
      expect(isWildDreamHost('https://www.wilddream.net'), isTrue);
      expect(isWildDreamHost('https://wilddream.net'), isTrue);
      expect(isWildDreamHost('wilddream.net'), isTrue);
      expect(isWildDreamHost('https://static.zjuapa.com'), isTrue);
      expect(isWildDreamHost('https://zjuapa.com'), isFalse);
      expect(isWildDreamHost('https://example.com'), isFalse);
      expect(
        parseWildDreamLink('https://www.wilddream.net/Art/view/47320')?.postId,
        47320,
      );
      expect(
        parseWildDreamLink('https://static.zjuapa.com/Art/view/47320')?.url,
        'https://www.wilddream.net/Art/view/47320',
      );
      expect(
        parseWildDreamLink('https://www.wilddream.net/user/vilani')?.username,
        'vilani',
      );
      expect(
        parseWildDreamLink(
          'https://static.zjuapa.com/art/userpage/gallery/'
          'userpagename/vilani/sort/favcount',
        )?.username,
        'vilani',
      );
      expect(parseWildDreamLink('https://www.wilddream.net/'), isNull);
      expect(parseWildDreamLink('https://e621.net/posts/1'), isNull);
      expect(
        wildDreamPostUrl(47320),
        'https://www.wilddream.net/Art/view/47320',
      );
      expect(
        wildDreamGalleryPath('vilani'),
        '/art/userpage/gallery/userpagename/vilani/sort/dateline',
      );
      expect(
        const WildDreamLinkParser()
            .parse('https://static.zjuapa.com/Art/view/47320')
            ?.host,
        'https://www.wilddream.net',
      );
    });

    test('query translation covers home/keyword/user/id/rating/fav', () {
      expect(wildDreamSearchQuery('').kind, WildDreamQueryKind.list);
      expect(wildDreamSearchQuery('').keyword, '');
      expect(wildDreamSearchQuery('furry').keyword, 'furry');
      // Chinese and multi-word keywords stay verbatim.
      expect(wildDreamSearchQuery('狼').keyword, '狼');
      expect(wildDreamSearchQuery('Turkish angora').keyword, 'Turkish angora');
      expect(wildDreamSearchQuery('user:vilani').username, 'vilani');
      expect(
        wildDreamSearchQuery('uploader:vilani').kind,
        WildDreamQueryKind.user,
      );
      expect(wildDreamSearchQuery('artist:@vilani').username, 'vilani');
      expect(wildDreamSearchQuery('id:47320').postId, 47320);
      expect(wildDreamSearchQuery('furry rating:s').rating, 's');
      final fav = wildDreamSearchQuery('fav:vilani');
      expect(fav.kind, WildDreamQueryKind.favorites);
      expect(fav.username, 'vilani');
      expect(fav.favoriteMe, isFalse);
      final favMe = wildDreamSearchQuery('fav:me');
      expect(favMe.kind, WildDreamQueryKind.favorites);
      expect(favMe.favoriteMe, isTrue);
      expect(
        () => wildDreamSearchQuery('fav:'),
        throwsA(isA<WildDreamException>()),
      );
      expect(wildDreamSearchQuery('').sort, 'newest');
      expect(wildDreamSearchQuery('order:newest').sort, 'newest');
      expect(wildDreamSearchQuery('order:rank').sort, 'popular_week');
      expect(wildDreamSearchQuery('order:popular').sort, 'popular_week');
      expect(
        wildDreamSearchQuery('furry order:popular_month').sort,
        'popular_month',
      );
      expect(
        () => wildDreamSearchQuery('rating:q'),
        throwsA(isA<WildDreamException>()),
      );
    });

    test('glossary glosses chips, raw tag stays searchable', () {
      expect(wildDreamTagLabel('狼'), '狼 · lobo');
      expect(wildDreamTagLabel('龙'), '龙 · dragón');
      expect(wildDreamTagLabel('furry'), 'furry');
      expect(wildDreamTagLabel('龙凤双宝'), '龙凤双宝');
      expect(wildDreamSearchQuery('狼').keyword, '狼');
    });

    test('published/manual/tag links round-trip WildDream', () {
      final parsed = parsePublishedPostUrl(
        'https://static.zjuapa.com/Art/view/47320',
      )!;
      expect(parsed.host, 'wilddream.net');
      expect(parsed.postId, 47320);
      expect(parsed.url, 'https://www.wilddream.net/Art/view/47320');
      expect(
        manualPublishedUrl(host: 'https://www.wilddream.net', postId: 47320),
        'https://www.wilddream.net/Art/view/47320',
      );
      expect(
        parseCharacterPublicationLink(
          'https://www.wilddream.net/Art/view/47320',
        )?.kind,
        'wilddream',
      );
      expect(
        uploaderSearchTag('https://www.wilddream.net', 'vilani'),
        'user:vilani',
      );
    });

    test('preset, guest status and session status', () {
      final SourcePreset? preset = sourcePresetForHost(
        'https://www.wilddream.net',
      );
      expect(preset?.name, 'WildDream Art');
      expect(preset?.isWildDream, isTrue);
      expect(
        identityStatus(
          const Identity(
            id: 1,
            host: 'https://www.wilddream.net',
            username: null,
            headers: null,
          ),
        ),
        IdentityStatus.ok,
      );
      // Username without a session: warning (guest browsing
      // still works); with a session: ok.
      expect(
        identityStatus(
          const Identity(
            id: 1,
            host: 'https://www.wilddream.net',
            username: 'someone',
            headers: null,
          ),
        ),
        IdentityStatus.warning,
      );
      expect(
        identityStatus(
          const Identity(
            id: 1,
            host: 'https://www.wilddream.net',
            username: 'someone',
            headers: {'cookie': 'session=abc'},
          ),
        ),
        IdentityStatus.ok,
      );
      expect(hasWildDreamSession(null), isFalse);
      expect(hasWildDreamSession({'cookie': 'cf_clearance=abc'}), isFalse);
      expect(hasWildDreamSession({'cookie': '_ga=abc'}), isFalse);
      expect(hasWildDreamSession({'cookie': 'whatever=abc'}), isTrue);
      expect(wildDreamSessionCookieAllowed('www.wilddream.net'), isTrue);
      expect(wildDreamSessionCookieAllowed('wilddream.net'), isFalse);
      expect(wildDreamSessionCookieAllowed('static.zjuapa.com'), isFalse);
      expect(wildDreamSessionCookieAllowed('link.wilddream.net'), isFalse);
      // Capture proof: logout nav + a real cookie, off the
      // login page; guest page never lights.
      expect(
        wildDreamCaptureSessionReady(
          cookies: {'whatever': 'abc'},
          pageHtml: '<a href="/Art/login/logout">Log out</a>',
          pageUrl: 'https://www.wilddream.net/',
        ),
        isTrue,
      );
      expect(
        wildDreamCaptureSessionReady(
          cookies: {'whatever': 'abc'},
          pageHtml: '<a href="/Art/login/logout">Log out</a>',
          pageUrl: wildDreamLoginUrl,
        ),
        isFalse,
      );
      expect(
        wildDreamCaptureSessionReady(
          cookies: {'cf_clearance': 'abc'},
          pageHtml: '<a href="/Art/login/logout">Log out</a>',
          pageUrl: 'https://www.wilddream.net/',
        ),
        isFalse,
      );
      expect(
        wildDreamCaptureSessionReady(
          cookies: {'whatever': 'abc'},
          pageHtml: '<a href="/login">Log in</a>',
          pageUrl: 'https://www.wilddream.net/',
        ),
        isFalse,
      );
      // §504: cold wdlogin 500 needs the www-home fallback;
      // a normal login page / www page does not.
      expect(wildDreamHomeUrl, 'https://www.wilddream.net/');
      expect(
        wildDreamCaptureNeedsHomeFallback(
          pageHtml: '<h1>500 Internal Server Error</h1>',
          pageUrl: wildDreamLoginUrl,
        ),
        isTrue,
      );
      expect(
        wildDreamCaptureNeedsHomeFallback(
          pageHtml: '<form>Log in</form>',
          pageUrl: wildDreamLoginUrl,
        ),
        isFalse,
      );
      expect(
        wildDreamCaptureNeedsHomeFallback(
          pageHtml: '<h1>500 Internal Server Error</h1>',
          pageUrl: wildDreamHomeUrl,
        ),
        isFalse,
      );
    });
  });

  group('client', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://www.wilddream.net',
      username: null,
      headers: null,
    );

    PostClient postClient(_FakeAdapter adapter, {Identity? as}) => PostClient(
      dio: _dio(adapter),
      pools: PoolClient(dio: _dio(adapter), identity: as ?? identity),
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
      identity: as ?? identity,
    );

    const Identity signedIn = Identity(
      id: 2,
      host: 'https://www.wilddream.net',
      username: 'someone',
      headers: {'cookie': 'session=abc'},
    );

    test('home is sort=newest no keyword; page 2 is real', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/Art/index/index',
          (_) => _html(loadHtml('search-furry.html')),
        ),
      ]);
      final PostClient client = postClient(adapter);
      expect((await client.page()).map((post) => post.id), [47320, 47145]);
      expect(adapter.requests.first.uri.host, 'www.wilddream.net');
      expect(adapter.requests.first.uri.queryParameters, {
        'sort': 'newest',
        'page': '1',
      });
      expect((await client.page(page: 2)).map((post) => post.id), [
        47320,
        47145,
      ]);
      expect(adapter.requests.last.uri.queryParameters, {
        'sort': 'newest',
        'page': '2',
      });
      // order:rank is the popular-week index.
      await client.page(query: {'tags': 'order:rank'}, page: 3);
      expect(adapter.requests.last.uri.queryParameters, {
        'sort': 'popular_week',
        'page': '3',
      });
    });

    test('keyword verbatim and user gallery hit their endpoints', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/Art/index/index',
          (_) => _html(loadHtml('search-furry.html')),
        ),
        (
          (options) =>
              options.uri.path == '/art/userpage/gallery' &&
              options.uri.queryParameters['userpagename'] == 'vilani',
          (_) => _html(loadHtml('gallery-vilani.html')),
        ),
      ]);
      final PostClient client = postClient(adapter);
      await client.page(query: {'tags': '狼'}, page: 2);
      expect(adapter.requests.last.uri.queryParameters['page'], '2');
      expect(adapter.requests.last.uri.queryParameters['keyword'], '狼');
      expect(adapter.requests.last.uri.queryParameters['sort'], 'newest');
      for (final String query in [
        'user:vilani',
        'uploader:vilani',
        'artist:vilani',
      ]) {
        final List<Post> posts = await client.page(query: {'tags': query});
        expect(posts.first.id, 12049, reason: query);
        expect(adapter.requests.last.uri.path, '/art/userpage/gallery');
        expect(adapter.requests.last.uri.queryParameters, {
          'userpagename': 'vilani',
          'sort': 'dateline',
          'page': '1',
        });
      }
    });

    test('www 403 falls back to mirror; both failing is exact', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.host == 'www.wilddream.net',
          (_) => _html('blocked', status: 403),
        ),
        (
          (options) => options.uri.host == 'static.zjuapa.com',
          (_) => _html(loadHtml('search-furry.html')),
        ),
      ]);
      final PostClient client = postClient(adapter);
      expect((await client.page()).first.id, 47320);
      expect(adapter.requests.map((r) => r.uri.host), [
        'www.wilddream.net',
        'static.zjuapa.com',
      ]);
      // The answering host is remembered: next read starts there.
      await client.page(query: {'tags': 'furry'});
      expect(adapter.requests.last.uri.host, 'static.zjuapa.com');

      wildDreamResetPreferredHost();
      final _FakeAdapter dead = _FakeAdapter([
        ((_) => true, (_) => _html('blocked', status: 403)),
      ]);
      await expectLater(
        () async => postClient(dead).page(),
        throwsA(
          isA<WildDreamException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('www.wilddream.net: HTTP 403'),
              contains('static.zjuapa.com: HTTP 403'),
              // No duplicated "did not answer" (Okami,
              // 2026-12-12).
              isNot(contains('did not answer. WildDream')),
            ),
          ),
        ),
      );
    });

    test('detail merges; byIds skips failures', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/Art/index/index',
          (_) => _html(loadHtml('search-furry.html')),
        ),
        (
          (options) => options.uri.path == '/Art/view/47320',
          (_) => _html(loadHtml('detail-47320.html')),
        ),
        (
          (options) => options.uri.path == '/Art/view/9999',
          (_) => _html('gone', status: 404),
        ),
      ]);
      final PostClient client = postClient(adapter);
      await client.page();
      final Post post = await client.get(id: 47320);
      expect(post.tags['general'], contains('furry'));
      expect(post.preview, contains('/thumb/47320.webp'));
      final List<Post> found = await client.byIds(ids: [47320, 9999]);
      expect(found.map((post) => post.id), [47320]);
    });

    test('guest writes guard before network', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final PostClient client = postClient(adapter);
      await expectLater(
        () async => client.addFavorite(1),
        throwsA(
          isA<WildDreamException>().having(
            (error) => error.message,
            'message',
            contains('website session'),
          ),
        ),
      );
      await expectLater(
        () async => client.removeFavorite(1),
        throwsA(isA<WildDreamException>()),
      );
      await expectLater(
        () async => client.favorites(),
        throwsA(isA<WildDreamException>()),
      );
      await expectLater(
        () async => client.page(query: {'tags': 'fav:me'}),
        throwsA(isA<WildDreamException>()),
      );
      expect(
        () => client.vote(id: 1, upvote: true, replace: true),
        throwsUnsupportedError,
      );
      expect(
        () => client.update(id: 1, data: const {}),
        throwsUnsupportedError,
      );
      // No artist queries: an honest empty row, no request.
      expect(await client.artistRecommendations(id: 1), isEmpty);
      expect(adapter.requests, isEmpty);
    });

    test('signed-in favorites, toggle and cookie scoping', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/art/userpage/fav',
          (_) => _html(loadHtml('gallery-vilani.html')),
        ),
        (
          (options) =>
              options.uri.path == '/art/artwork/addfav/artworkid/12049',
          (_) => _html('1'),
        ),
        (
          (options) =>
              options.uri.path == '/art/artwork/deletefav/artworkid/12049',
          (_) => _html('1'),
        ),
        (
          (options) => options.uri.path == '/art/artwork/addfav/artworkid/9999',
          (_) => _html('<html>Please log in</html>'),
        ),
      ]);
      final PostClient client = postClient(adapter, as: signedIn);
      // Favorites section and fav:me read the own fav page,
      // paged, marked favorited, cookie on www only.
      final List<Post> favs = await client.favorites(page: 2);
      expect(favs.first.id, 12049);
      expect(favs.every((post) => post.isFavorited), isTrue);
      expect(adapter.requests.last.uri.host, 'www.wilddream.net');
      expect(adapter.requests.last.uri.queryParameters, {
        'userpagename': 'someone',
        'page': '2',
      });
      expect(adapter.requests.last.headers['cookie'], 'session=abc');
      final List<Post> favMe = await client.page(query: {'tags': 'fav:me'});
      expect(favMe.first.isFavorited, isTrue);
      // Someone else's favorites are not marked as own.
      final List<Post> other = await client.page(query: {'tags': 'fav:vilani'});
      expect(other.every((post) => !post.isFavorited), isTrue);
      expect(
        adapter.requests.last.uri.queryParameters['userpagename'],
        'vilani',
      );
      // Toggle waits for the site's "1".
      await client.addFavorite(12049);
      expect(
        adapter.requests.last.uri.path,
        '/art/artwork/addfav/artworkid/12049',
      );
      expect(adapter.requests.last.headers['cookie'], 'session=abc');
      await client.removeFavorite(12049);
      expect(
        adapter.requests.last.uri.path,
        '/art/artwork/deletefav/artworkid/12049',
      );
      // Anything but "1" is a readable session error.
      await expectLater(
        () async => client.addFavorite(9999),
        throwsA(
          isA<WildDreamException>().having(
            (error) => error.message,
            'message',
            contains('session may have expired'),
          ),
        ),
      );
    });

    test('session cookie never reaches the mirror', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.host == 'www.wilddream.net',
          (_) => _html('blocked', status: 403),
        ),
        (
          (options) => options.uri.host == 'static.zjuapa.com',
          (_) => _html(loadHtml('search-furry.html')),
        ),
      ]);
      final PostClient client = postClient(adapter, as: signedIn);
      expect((await client.page()).first.id, 47320);
      expect(adapter.requests.first.headers['cookie'], 'session=abc');
      expect(adapter.requests.last.uri.host, 'static.zjuapa.com');
      expect(adapter.requests.last.headers['cookie'], '');
    });

    test('walled signed www retries without clearance cookies', () async {
      // Phone 2026-12-11: www 403 on Favorites and like with
      // the full captured jar; the session alone must retry,
      // in the HAR browser/ajax shape, cookie www-only.
      const Identity jarred = Identity(
        id: 4,
        host: 'https://www.wilddream.net',
        username: 'someone',
        headers: {'cookie': 'session=abc; cf_clearance=xyz; _ga=1'},
      );
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/art/userpage/fav' &&
              (options.headers['cookie'] as String).contains('cf_'),
          (_) => _html('blocked', status: 403),
        ),
        (
          (options) => options.uri.path == '/art/userpage/fav',
          (_) => _html(loadHtml('gallery-vilani.html')),
        ),
        (
          (options) =>
              options.uri.path.contains('addfav') &&
              (options.headers['cookie'] as String).contains('cf_'),
          (_) => _html('blocked', status: 403),
        ),
        ((options) => options.uri.path.contains('addfav'), (_) => _html('1')),
      ]);
      final PostClient client = postClient(adapter, as: jarred);
      final List<Post> favs = await client.favorites();
      expect(favs.first.id, 12049);
      expect(adapter.requests[0].headers['sec-fetch-mode'], 'navigate');
      expect(adapter.requests[0].headers['Accept'], contains('text/html'));
      expect(adapter.requests[1].headers['cookie'], 'session=abc');
      await client.addFavorite(12049);
      final RequestOptions like = adapter.requests.last;
      expect(like.headers['cookie'], 'session=abc');
      expect(like.headers['Accept'], '*/*');
      expect(like.headers['sec-fetch-mode'], 'cors');
      expect(
        like.headers['Referer'],
        'https://www.wilddream.net/Art/view/12049',
      );
      expect(
        wildDreamSessionOnlyCookie('a=1; cf_bm=x; _gid=y; b=2'),
        'a=1; b=2',
      );
    });

    test('public favorites without session fail legibly', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        ((_) => true, (_) => _html('blocked', status: 403)),
      ]);
      const Identity namedNoSession = Identity(
        id: 3,
        host: 'https://www.wilddream.net',
        username: 'someone',
        headers: null,
      );
      final PostClient client = postClient(adapter, as: namedNoSession);
      await expectLater(
        () async => client.favorites(),
        throwsA(
          isA<WildDreamException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('without a website session'),
              contains('Connect the session'),
            ),
          ),
        ),
      );
      // The attempt was made (public read), on www first.
      expect(adapter.requests.first.uri.path, '/art/userpage/fav');
    });

    test('fetch by link, user profile and availability', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/Art/view/47320',
          (_) => _html(loadHtml('detail-47320.html')),
        ),
        (
          (options) => options.uri.path.contains('/userpagename/vilani/'),
          (_) => _html(loadHtml('gallery-vilani.html')),
        ),
        (
          (options) => options.uri.path == '/Art/index/index',
          (_) => _html(loadHtml('search-furry.html')),
        ),
      ]);
      final Dio dio = _dio(adapter);
      final Post? post = await fetchWildDreamPostByLink(
        dio,
        'https://static.zjuapa.com/Art/view/47320',
      );
      expect(post?.uploaderName, 'MockeryLloyd');
      expect(post?.file, contains('/preview/47320.webp'));

      final UserClient users = UserClient(dio: dio, identity: identity);
      final User user = await users.getByName(name: 'vilani');
      expect(user.name, 'vilani');
      expect(user.id, 2831);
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

    test('publication link resolves with tags', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/Art/view/47320',
          (_) => _html(loadHtml('detail-47320.html')),
        ),
      ]);
      final PublicationLinkResolution resolution = await resolvePublicationLink(
        'https://www.wilddream.net/Art/view/47320',
        dio: _dio(adapter),
      );
      expect(resolution, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          resolution as PublicationLinkResolved;
      expect(resolved.host, 'wilddream.net');
      expect(resolved.kind, 'wilddream');
      expect(resolved.post.tags['general'], contains('furry'));
    });
  });

  group('video (HAR 2026-12-11)', () {
    test('type:video maps to index typeid=7', () {
      expect(wildDreamSearchQuery('type:video').typeId, 7);
      expect(wildDreamSearchQuery('type:image').typeId, 1);
      expect(wildDreamSearchQuery('').typeId, isNull);
    });

    test('video cards parse from video_cover with offset id', () {
      final page = wildDreamListPageFromHtml(
        '<html><body>WildDream '
        '<div><a href="/video/view/178">'
        '<img src="/Public/uploads/video_cover/178.jpg" '
        'alt="My video by TommyWest"></a></div>'
        '</body></html>',
      );
      expect(page.posts, hasLength(1));
      expect(page.posts.single.id, wildDreamVideoIdOffset + 178);
      expect(page.posts.single.ext, 'mp4');
      expect(
        page.posts.single.sources.first,
        'https://www.wilddream.net/video/view/178',
      );
    });
  });

  group('guards', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://www.wilddream.net',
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
        () async => TagClient(dio: dio).preview(tags: 'furry'),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TagClient(dio: dio).aliases(),
        throwsUnsupportedError,
      );
      expect(await TagClient(dio: dio).autocomplete(search: 'fu'), isEmpty);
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
  group('comic folders are pools', () {
    test('gallery sidebar folder links parse, tags excluded', () {
      const String html =
          '<a href="/art/userpage/gallery?userpagename=dorm305&folderid=&tagname=furry">furry</a>'
          '<a href="/art/userpage/gallery/userpagename/dorm305/folderid/679">Bethellium</a>'
          '<a href="/art/userpage/gallery?userpagename=dorm305&folderid=679">dup</a>'
          '<a href="/Art/Userpage/addfolder">New Collection</a>'
          '<a href="/art/userpage/comic_reader/folderid/700">Reader comic</a>';
      final folders = wildDreamComicFoldersFromHtml(html, username: 'dorm305');
      expect(folders.map((f) => f.id), [679, 700]);
      expect(folders.first.name, 'Bethellium');
      expect(folders.first.searchTags, 'user:dorm305 folder:679');
      expect(
        folders.first.readerUrl,
        'https://www.wilddream.net/art/userpage/comic_reader/folderid/679',
      );
    });

    test('folder search needs artist and carries folder id', () {
      final query = wildDreamSearchQuery('user:dorm305 folder:679');
      expect(query.kind, WildDreamQueryKind.user);
      expect(query.folderId, 679);
      expect(
        () => wildDreamSearchQuery('folder:679'),
        throwsA(isA<WildDreamException>()),
      );
    });
  });
}

Dio _dio(_FakeAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'https://www.wilddream.net'))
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
