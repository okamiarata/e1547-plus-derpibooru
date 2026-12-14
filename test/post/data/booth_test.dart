import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/tag_sync.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseBoothLink', () {
    test('item, shop and search links', () {
      expect(
        parseBoothLink('https://booth.pm/en/items/5502722')?.itemId,
        5502722,
      );
      expect(parseBoothLink('sake-n.booth.pm/items')?.shop, 'sake-n');
      expect(
        parseBoothLink('https://booth.pm/en/search/vroid?adult=include')?.query,
        'vroid',
      );
      expect(parseBoothLink('https://example.com/@x'), isNull);
    });

    test('link parser resolves to Gallery post/user/search', () {
      const parser = BoothLinkParser();
      expect(parser.parse('https://booth.pm/en/items/111')?.id, 111);
      expect(parser.parse('https://test.booth.pm/')?.id, 'test');
      expect(parser.parse('https://booth.pm/en/search/dragon')?.query, {
        'tags': 'dragon',
      });
    });
  });

  group('boothSearchQuery', () {
    test('home, hot, keyword, shop and item', () {
      expect(boothSearchQuery('').kind, BoothQueryKind.home);
      expect(boothSearchQuery('order:rank').popular, isTrue);
      // Display filters HAR: Popularity/New/Loves/Price.
      expect(boothSearchQuery('order:loves').sort, 'wish_lists');
      expect(
        boothListingUrl(boothSearchQuery('order:price_asc'), page: 1),
        contains('sort=price_asc'),
      );
      expect(
        boothListingUrl(
          boothSearchQuery('category:music_general order:price_desc'),
          page: 1,
        ),
        allOf(
          contains('/browse/Music%20(General)'),
          contains('sort=price_desc'),
        ),
      );
      expect(boothCategories, contains('Arts'));
      expect(boothCanonicalCategory('3d props'), '3D Props');
      expect(boothSearchQuery('dragon').keyword, 'dragon');
      expect(boothSearchQuery('user:Sake-N').shop, 'sake-n');
      expect(boothSearchQuery('id:111').itemId, 111);
      expect(
        boothListingUrl(boothSearchQuery('order:rank'), page: 2),
        contains('sort=popularity'),
      );
      expect(
        boothListingUrl(boothSearchQuery('user:sake-n'), page: 3),
        'https://sake-n.booth.pm/en/items?page=3',
      );
    });
  });

  test('listing parses grid posts with yen price, shop and adult mark', () {
    final posts = boothPostsFromHtml('''
      <ul>
        <div class="item-card l-card" data-product-id="111" data-product-brand="sake-n">
          <a class="js-thumbnail-image item-card__thumbnail-image" data-original="https://booth.pximg.net/a.jpg" style="background-image: url(https://booth.pximg.net/a.jpg);" href="https://booth.pm/en/items/111"></a>
          <div class="item-card__category"><a class="item-card__category-anchor" href="https://booth.pm/en/browse/Goods">Goods</a></div>
          <div class="item-card__title"><a href="/en/items/111">Acrylic stand</a></div>
          <a href="https://sake-n.booth.pm/"><img class="user-avatar" src="https://booth.pximg.net/avatar.jpg"><div class="item-card__shop-name">Sake Shop</div></a>
          <div class="price">1,500 JPY</div>
        </div>
        <li class="item-card l-card" data-product-id="222" data-product-brand="fallback">
          <a class="js-thumbnail-image" data-original="//booth.pximg.net/b.jpg" href="https://booth.pm/en/items/222"></a>
          <div class="l-item-card-badge"><span class="badge adult">Adult</span></div>
          <div class="item-card__title"><a href="/en/items/222">Doujinshi</a></div>
          <div class="price">800 JPY</div>
        </li>
        <li class="item"><a href="/en/items/111">dupe</a></li>
      </ul>
      ''', shop: 'fallback');
    expect(posts, hasLength(2));
    expect(posts.first.id, 111);
    expect(posts.first.uploaderName, 'sake-n');
    expect(posts.first.description, contains('Price: 1,500 JPY'));
    expect(posts.first.preview, 'https://booth.pximg.net/a.jpg');
    expect(posts.first.description, contains('Category: Goods'));
    expect(posts.first.description, contains('Sake Shop'));
    expect(posts.first.sources.first, 'https://booth.pm/en/items/111');
    expect(posts.first.rating, Rating.s);
    expect(posts.last.rating, Rating.e);
    expect(posts.last.uploaderName, 'fallback');
    expect(posts.last.preview, 'https://booth.pximg.net/b.jpg');
  });

  test('detail parses title, price, shop and adult mark', () {
    final post = boothPostFromDetailHtml('''
      <html><head>
        <meta property="og:title" content="Big Doujin">
        <meta property="og:image" content="https://booth.pximg.net/c.jpg">
        <meta property="og:description" content="A book.">
      </head><body>
        <a href="https://sake-n.booth.pm/">shop</a>
        <span class="badge adult">Adult</span><div>2,200 JPY</div>
      </body></html>
      ''', id: 333);
    expect(post.description, contains('Big Doujin'));
    expect(post.description, contains('Price: 2,200 JPY'));
    expect(post.uploaderName, 'sake-n');
    expect(post.rating, Rating.e);
    expect(post.preview, 'https://booth.pximg.net/c.jpg');
  });

  test('BOOTH item is a publication link (FANBOX body link)', () {
    final parsed = parseCharacterPublicationLink(
      'https://booth.pm/en/items/111',
    );
    expect(parsed?.kind, 'booth');
    expect(parsed?.id, 111);
    expect(parseCharacterPublicationLink('https://sake-n.booth.pm/'), isNull);
  });

  test('BOOTH identity uses the Pixiv family session, not guest', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final IdentityRepository repo = IdentityRepository(db);
    const Map<String, String> jar = {
      'Cookie': 'PHPSESSID=1_x; FANBOXSESSID=y; _plaza_session_nktz7u=z',
    };
    // BOOTH guest created first (the phone state), Pixiv
    // signed in after: activating BOOTH heals it from Pixiv.
    final Identity booth = await repo.add(
      const IdentityRequest(host: 'https://booth.pm'),
    );
    expect(hasPixivFamilySession(booth.headers, 'booth.pm'), isFalse);
    await repo.add(
      const IdentityRequest(
        host: 'https://www.pixiv.net',
        username: '1',
        headers: jar,
      ),
    );
    final Identity healed = await repo.healPixivFamilySession(booth);
    // §109: the guest row takes the family username, not
    // Anonymous.
    expect(healed.username, '1');
    expect(
      pixivFamilyCookieHeader(healed.headers, 'booth.pm'),
      '_plaza_session_nktz7u=z',
    );
    // A fresh BOOTH identity inherits the jar on creation.
    final Identity booth2 = await repo.add(
      const IdentityRequest(host: 'https://booth.pm', username: 'other'),
    );
    expect(hasPixivFamilySession(booth2.headers, 'booth.pm'), isTrue);
  });

  test('BOOTH is a Gallery preset', () {
    final preset = sourcePresets.where((p) => p.name == 'BOOTH').single;
    expect(preset.host, 'https://booth.pm');
    expect(preset.isBooth, isTrue);
  });
  test('BOOTH/FANBOX guest heals to the named profile (§109)', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final IdentityRepository repo = IdentityRepository(db);
    const Map<String, String> jar = {
      'Cookie': 'PHPSESSID=1_x; FANBOXSESSID=y; _plaza_session_nktz7u=z',
    };
    await repo.add(
      const IdentityRequest(
        host: 'https://www.pixiv.net',
        username: 'okamiarata',
        headers: jar,
      ),
    );
    // Guest rows saved before the username field existed.
    final Identity boothGuest = await repo.add(
      const IdentityRequest(host: 'https://booth.pm'),
    );
    final Identity healedBooth = await repo.healPixivFamilySession(boothGuest);
    expect(healedBooth.username, 'okamiarata');
    final Identity fanboxGuest = await repo.add(
      const IdentityRequest(host: 'https://www.fanbox.cc'),
    );
    final Identity healedFanbox = await repo.healPixivFamilySession(
      fanboxGuest,
    );
    expect(healedFanbox.username, 'okamiarata');
    // Adding BOOTH again as guest resolves to the named row
    // instead of a second Anonymous identity.
    final Identity duplicateGuest = await repo.add(
      const IdentityRequest(host: 'https://booth.pm'),
    );
    final Identity resolved = await repo.healPixivFamilySession(duplicateGuest);
    expect(resolved.username, 'okamiarata');
    expect(resolved.id, healedBooth.id);
  });

  test('adult switch, category, tag and account kinds (HAR)', () {
    expect(
      boothListingUrl(boothSearchQuery('rating:s'), page: 2),
      'https://booth.pm/en/items?page=2&sort=new',
    );
    expect(
      boothListingUrl(boothSearchQuery('rating:e'), page: 2),
      contains('adult=only'),
    );
    expect(
      boothListingUrl(boothSearchQuery(''), page: 2),
      contains('adult=include'),
    );
    expect(
      boothListingUrl(boothSearchQuery('type:music'), page: 1),
      contains('/en/browse/Music%20(General)'),
    );
    expect(
      boothListingUrl(boothSearchQuery('type:video'), page: 1),
      contains('/en/browse/Animation'),
    );
    expect(
      boothListingUrl(boothSearchQuery('type:web'), page: 1),
      contains('/en/browse/Software'),
    );
    expect(
      boothListingUrl(boothSearchQuery('type:reading'), page: 1),
      contains('/en/browse/Novels%20%26%20Books'),
    );
    // Served BOOTH links open in English, not /ja.
    expect(
      boothEnglishUrl('https://booth.pm/ja/items/111'),
      'https://booth.pm/en/items/111',
    );
    expect(
      boothEnglishUrl('https://sake-n.booth.pm/items/111'),
      'https://booth.pm/en/items/111',
    );
    expect(
      boothEnglishUrl('https://sake-n.booth.pm/'),
      'https://sake-n.booth.pm/en',
    );
    expect(boothShopUrl('sake-n'), 'https://sake-n.booth.pm/en');
    expect(
      boothListingUrl(boothSearchQuery('furry tag:Original'), page: 2),
      contains('tags%5B%5D=Original'),
    );
    expect(boothSearchQuery('fav:me').kind, BoothQueryKind.favorites);
    expect(boothSearchQuery('following:me').kind, BoothQueryKind.following);
    // §337: Post Updates = dashboard paginated; Follows list
    // = following-shop-card rows only (not recommended).
    expect(
      boothListingUrl(boothSearchQuery('following:me'), page: 2),
      'https://accounts.booth.pm/dashboard?page=2',
    );
    final List<BoothFollow> follows = boothFollowsFromHtml(
      '<div class="l-recommended-shop">'
      '<a href="https://recommended.booth.pm/">Rec</a></div>'
      '<div class="following-shop-card">'
      '<a href="https://mofumofumotimoti.booth.pm/">'
      '<div class="user-avatar" style="background-image: '
      'url(https://booth.pximg.net/users/1/icon.png)"></div></a>'
      '<a class="text-ui" href="https://mofumofumotimoti.booth.pm/">'
      'Mofu Shop</a>'
      '<div class="js-follow-button" '
      'data-follow-path="/follow/mofumofumotimoti" '
      'data-is-following="" data-subdomain="mofumofumotimoti"></div>'
      '</div>',
    );
    expect(follows, hasLength(1));
    expect(follows.single.shop, 'mofumofumotimoti');
    expect(follows.single.name, 'Mofu Shop');
    expect(follows.single.avatarUrl, contains('icon.png'));
    expect(boothSearchQuery('library:me').kind, BoothQueryKind.library);
    expect(boothSearchQuery('history:me').kind, BoothQueryKind.history);
  });

  test('shop data-item JSON and wish/history item lists', () {
    final item = {
      'id': 8850274,
      'name': 'Acrylic stand',
      'price': '6,500 JPY',
      'is_adult': false,
      'category': {
        'name': {'en': 'Acrylic Figure'},
        'url': 'https://booth.pm/en/browse/Acrylic%20Figure',
      },
      'shop': {'name': 'Yamame BOOTH', 'url': 'https://yamame513.booth.pm/'},
      'thumbnail_image_urls': ['https://booth.pximg.net/c.jpg'],
      'music': null,
    };
    final posts = boothPostsFromHtml(
      '<span class="shop-name-label">Yamame BOOTH</span>'
      '<ul><li class="js-mount-point-shop-item-card"'
      'data-item="${jsonEncode(item).replaceAll('"', '&quot;')}"></li></ul>',
      shop: 'yamame513',
    );
    expect(posts.single.uploaderName, 'yamame513');
    expect(posts.single.preview, 'https://booth.pximg.net/c.jpg');
    final wish = boothPostsFromItemListJson({
      'items': [item],
      'pagination': {},
    }, favorited: true);
    expect(wish.single.isFavorited, isTrue);
    expect(boothPostsFromItemListJson([item]).single.id, 8850274);
  });

  test('detail JSON: music sound, tracks, wish state', () {
    final post = boothPostFromDetailJson({
      'id': 6801491,
      'name': 'Best Album',
      'price': '1,500 JPY~',
      'is_adult': false,
      'published_at': '2025-04-18T19:34:06.000+09:00',
      'description': 'Album.',
      'wish_lists_count': 682,
      'wished': true,
      'category': {'name': 'Music (General)'},
      'shop': {'name': '7uta.com SHOP', 'subdomain': '7uta-nayuta'},
      'images': [
        {'original': 'https://booth.pximg.net/cover.jpg'},
      ],
      'sound': {
        'full_url': 'https://s6.booth.pm/x/full/a.mp3',
        'short_url': 'https://s6.booth.pm/x/short/a.mp3',
      },
      'tracks': [
        [
          {'track_number': 1, 'title': 'Song', 'artist': 'nayuta'},
        ],
      ],
      'tags': [
        {'name': 'Original'},
      ],
    }, id: 6801491);
    expect(post.ext, 'mp3');
    expect(post.file, contains('/full/'));
    expect(post.preview, 'https://booth.pximg.net/cover.jpg');
    expect(post.uploaderName, '7uta-nayuta');
    expect(post.favCount, 682);
    expect(post.isFavorited, isTrue);
    expect(post.description, contains('1. Song — nayuta'));
  });

  test('age gate named; listing retries safe then guest', () async {
    const String gate =
        '<html><body>Age confirmation: are you over 18? '
        'Confirm to view adult content.</body></html>';
    expect(isBoothAgeGateHtml(gate), isTrue);
    // The gate carries recommended safe cards; they do
    // not clear it (phone home: a dozen cards, then end).
    expect(
      isBoothAgeGateHtml(
        '<div id="age-confirmation">confirm</div>'
        '<div class="item-card" data-product-id="1"></div>',
      ),
      isTrue,
    );
    expect(isBoothAgeGateHtml('<div class="item-card">adult</div>'), isFalse);
    // Phone 2026-12-11 night: signed in on BOOTH itself,
    // session saved, adult listing still empty. The safe
    // retry must run even with a session, and if the saved
    // cookie is what BOOTH walls, the public listing is
    // retried as a real guest (empty Cookie, transport flag).
    const String card =
        '<div class="item-card" data-product-id="111" '
        'data-product-brand="sake-n">'
        '<a class="item-card__thumbnail-image" '
        'data-original="https://booth.pximg.net/a.jpg" '
        'href="https://booth.pm/en/items/111"></a>'
        '<div class="item-card__title">'
        '<a href="/en/items/111">Acrylic stand</a></div></div>';
    final _FakeAdapter adapter = _FakeAdapter([
      (
        (options) => options.uri.queryParameters['adult'] == 'include',
        (_) => _html(gate),
      ),
      ((options) => options.headers['Cookie'] == '', (_) => _html(card)),
      ((_) => true, (_) => _html(gate)),
    ]);
    const Identity identity = Identity(
      id: 1,
      host: 'https://booth.pm',
      username: null,
      headers: {'Cookie': '_plaza_session_nktz7u=z'},
    );
    Dio dio() =>
        Dio(BaseOptions(baseUrl: 'https://booth.pm'))
          ..httpClientAdapter = adapter;
    final PostClient client = PostClient(
      dio: dio(),
      pools: PoolClient(dio: dio(), identity: identity),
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
    final List<Post> posts = await client.page();
    expect(posts.single.id, 111);
    expect(adapter.requests, hasLength(3));
    // Browser navigation shape on every listing read (HAR).
    for (final RequestOptions request in adapter.requests) {
      expect(request.headers['sec-fetch-mode'], 'navigate');
      expect(request.headers['Referer'], 'https://booth.pm/');
    }
    expect(adapter.requests[1].uri.queryParameters['adult'], isNull);
    expect(adapter.requests.last.headers['Cookie'], '');
    expect(adapter.requests.last.extra['pixivTransportRetry'], isTrue);
  });
  test('adult confirmation cookie travels only to BOOTH', () {
    const headers = {'Cookie': '_plaza_session_nktz7u=z; PHPSESSID=p'};
    // Adult-asking request, jar never harvested it.
    expect(
      pixivFamilyCookieHeader(headers, 'booth.pm', boothAdultConfirmed: true),
      contains('adult=t'),
    );
    expect(
      pixivFamilyCookieHeader(headers, 'booth.pm'),
      isNot(contains('adult=')),
    );
    // Harvested confirmation wins and stays BOOTH-only.
    const confirmed = {'Cookie': '_plaza_session_nktz7u=z; adult=t'};
    expect(
      pixivFamilyCookieHeader(confirmed, 'accounts.booth.pm'),
      contains('adult=t'),
    );
    expect(
      pixivFamilyCookieHeader(confirmed, 'www.pixiv.net'),
      isNot(contains('adult=')),
    );
    // Age confirmation alone is not a session.
    expect(
      hasPixivFamilySession(const {'Cookie': 'adult=t'}, 'booth.pm'),
      isFalse,
    );
  });

  test('wish list reads page CSRF then JSON in HAR shape', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      (
        (options) => options.uri.path == '/wish_lists',
        (_) => _html('<meta name="csrf-token" content="tok">'),
      ),
      (
        (options) => options.uri.path == '/wish_list_name_items.json',
        (options) => options.headers['X-CSRF-Token'] == 'tok'
            ? _html(
                '{"items":[{"id":111,"name":"Stand","price":"100 JPY",'
                '"is_adult":false,"shop":{"name":"S",'
                '"url":"https://sake-n.booth.pm/"},'
                '"thumbnail_image_urls":["https://booth.pximg.net/a.jpg"]}],'
                '"pagination":{}}',
              )
            : _html('unauthorized', status: 401),
      ),
    ]);
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://booth.pm'))
      ..httpClientAdapter = adapter;
    final List<Post> posts = await boothWishListPosts(dio, page: 1);
    expect(posts.single.id, 111);
    expect(posts.single.isFavorited, isTrue);
    final RequestOptions json = adapter.requests.last;
    expect(json.headers['Accept'], 'application/json');
    expect(json.headers['Referer'], 'https://accounts.booth.pm/wish_lists');
    expect(json.headers['sec-fetch-site'], 'same-origin');
    expect(adapter.requests.first.headers['sec-fetch-site'], 'same-site');
  });
  test('wish list Dio 401 resolves via WebView reader', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      ((options) => true, (_) => _html('unauthorized', status: 401)),
    ]);
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://booth.pm'))
      ..httpClientAdapter = adapter;
    final WebsiteDocumentReader? previous = websiteDocumentReader;
    websiteDocumentReader = ({required host, required url}) async {
      if (url.contains('.json')) {
        return '<html><body><pre>{&quot;items&quot;:[{&quot;id&quot;:222,'
            '&quot;name&quot;:&quot;Web stand&quot;,&quot;price&quot;:'
            '&quot;100 JPY&quot;,&quot;is_adult&quot;:false,'
            '&quot;shop&quot;:{&quot;name&quot;:&quot;S&quot;,'
            '&quot;url&quot;:&quot;https://sake-n.booth.pm/&quot;},'
            '&quot;thumbnail_image_urls&quot;:[&quot;https://booth.pximg.net/a.jpg&quot;]}],'
            '&quot;pagination&quot;:{}}</pre></body></html>';
      }
      return '<meta name="csrf-token" content="tok">';
    };
    addTearDown(() => websiteDocumentReader = previous);
    final List<Post> posts = await boothWishListPosts(dio, page: 1);
    expect(posts.single.id, 222);
    expect(posts.single.isFavorited, isTrue);
  });

  test('Pixiv-only reconnect does not wipe BOOTH session (§124)', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final IdentityRepository repo = IdentityRepository(db);
    final Identity booth = await repo.add(
      const IdentityRequest(
        host: 'https://booth.pm',
        username: 'okamiarata',
        headers: {'Cookie': '_plaza_session_nktz7u=z; FANBOXSESSID=y'},
      ),
    );
    final Identity pixiv = await repo.add(
      const IdentityRequest(
        host: 'https://www.pixiv.net',
        username: 'okamiarata',
        headers: {'Cookie': 'PHPSESSID=1_x'},
      ),
    );
    // Reconnect Pixiv alone: its jar has no BOOTH cookie.
    await repo.replace(pixiv.copyWith(headers: {'Cookie': 'PHPSESSID=1_new'}));
    final Identity healed = await repo.healPixivFamilySession(booth);
    expect(hasPixivFamilySession(healed.headers, 'booth.pm'), isTrue);
    expect(
      pixivFamilyCookieHeader(healed.headers, 'booth.pm'),
      contains('_plaza_session_nktz7u=z'),
    );
    expect(
      mergePixivFamilyCookieHeaders('_plaza_session_nktz7u=z', 'PHPSESSID=p'),
      contains('_plaza_session_nktz7u=z'),
    );
  });

  test('own BOOTH profile without shop still loads (§124)', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      ((options) => true, (_) => _html('not found', status: 404)),
    ]);
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://booth.pm'))
      ..httpClientAdapter = adapter;
    final WebsiteDocumentReader? previous = websiteDocumentReader;
    websiteDocumentReader = null;
    addTearDown(() => websiteDocumentReader = previous);
    final User? own = await boothShopUser(dio, shop: 'okamiarata', own: true);
    expect(own?.name, 'okamiarata');
    expect(own?.stats?.levelString, 'BOOTH account');
    expect(await boothShopUser(dio, shop: 'okamiarata'), isNull);
  });

  test('Favorites hanging Dio+WebView times out honestly (§132)', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://booth.pm'))
      ..httpClientAdapter = _HangingAdapter();
    final WebsiteDocumentReader? previous = websiteDocumentReader;
    int reads = 0;
    websiteDocumentReader = ({required host, required url}) {
      reads++;
      return Completer<String>().future;
    };
    addTearDown(() => websiteDocumentReader = previous);
    final Stopwatch clock = Stopwatch()..start();
    await expectLater(
      boothWishListPosts(
        dio,
        page: 1,
        budget: const Duration(milliseconds: 300),
      ),
      throwsA(
        isA<BoothException>().having(
          (e) => e.message,
          'message',
          contains('took too long'),
        ),
      ),
    );
    expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
    // One WebView read only: the JSON document itself.
    expect(reads, 1);
  });

  test('profile hanging Dio+WebView times out honestly (§132)', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://booth.pm'))
      ..httpClientAdapter = _HangingAdapter();
    final WebsiteDocumentReader? previous = websiteDocumentReader;
    websiteDocumentReader = ({required host, required url}) =>
        Completer<String>().future;
    addTearDown(() => websiteDocumentReader = previous);
    await expectLater(
      boothShopUser(
        dio,
        shop: 'sake-n',
        budget: const Duration(milliseconds: 300),
      ),
      throwsA(
        isA<BoothException>().having(
          (e) => e.message,
          'message',
          contains('took too long'),
        ),
      ),
    );
    // Own profile still resolves instead of hanging.
    final User? own = await boothShopUser(
      dio,
      shop: 'okamiarata',
      own: true,
      budget: const Duration(milliseconds: 300),
    );
    expect(own?.name, 'okamiarata');
  });

  test('multi-image item is a pool of its images', () {
    final Map<String, Object?> item = {
      'name': 'Set',
      'price': '1,000 JPY',
      'is_adult': false,
      'shop': {'name': 'S', 'subdomain': 'sake-n'},
      'images': [
        {'original': 'https://booth.pximg.net/1.jpg'},
        {'original': 'https://booth.pximg.net/2.jpg'},
        {'original': 'https://booth.pximg.net/3.jpg'},
      ],
    };
    final Post root = boothPostFromDetailJson(item, id: 8483779);
    expect(root.id, 8483779);
    expect(root.relationships.children, hasLength(2));
    final Post page1 = boothPostFromDetailJson(item, id: 8483779, page: 1);
    expect(page1.id, boothItemImagePostId(8483779, 1));
    expect(page1.file, 'https://booth.pximg.net/2.jpg');
    expect(page1.relationships.parentId, 8483779);
    expect(page1.relationships.children, [boothItemImagePostId(8483779, 2)]);
    expect(page1.sources.first, 'https://booth.pm/en/items/8483779');
    expect(boothDecodeItemImagePostId(page1.id)?.page, 1);
    final Post page2 = boothPostFromDetailJson(item, id: 8483779, page: 2);
    expect(page2.relationships.children, isEmpty);
  });
}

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

class _HangingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => Completer<ResponseBody>().future;

  @override
  void close({bool force = false}) {}
}
