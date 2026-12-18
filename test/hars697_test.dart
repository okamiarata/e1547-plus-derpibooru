import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/data/presets.dart';
import 'package:e1547/post/data/ehentai.dart';
import 'package:e1547/post/data/mangadex.dart';
import 'package:e1547/studio/data/newgrounds_feed.dart';
import 'package:e1547/studio/data/picarto_feed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.body);
  final String body;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? s,
    Future<void>? c,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§697 Newgrounds favourites route/title', () async {
    const html = '<a href="/portal/view/123">Movie</a>';
    final adapter = _Adapter(html);
    final items = await fetchNewgroundsSocialFeed(
      headers: const {'Cookie': 'NG=abc'},
      dio: Dio()..httpClientAdapter = adapter,
      favourites: true,
    );
    expect(adapter.requests.single.uri.toString(), newgroundsFavouritesPageUrl);
    expect(items.single.feedUrl, newgroundsFavouritesFeedUrl);
    expect(items.single.feedTitle, newgroundsFavouritesFeedTitle);
  });

  test('§697 Picarto shop/commissions/following parse + NSFW gate', () {
    final shop = parsePicartoShopFeed({
      'data': [
        {
          'name': 'Pack',
          'slug': 'pack',
          'price': 1500,
          'content_rating': 'NSFW',
          'thumbnail_image': 'https://x/t.jpg',
          'channel': {'name': 'Seller', 'avatar': 'https://x/a.jpg'},
        },
        {
          'name': 'Safe',
          'slug': 'safe',
          'price': 500,
          'content_rating': 'SFW',
          'channel': {'name': 'Seller'},
        },
      ],
    });
    expect(shop.items, hasLength(1));
    expect(shop.items.single.link, contains('/explore/shop/Seller/safe'));
    final comm = parsePicartoCommissionsFeed({
      'data': [
        {
          'id': 1330,
          'title': 'Comic',
          'ecchi': true,
          'commission_images': [
            {'url': 'https://x/c.jpg'},
          ],
        },
      ],
    }, nsfw: true);
    expect(comm.items.single.link, contains('/commissions/1330'));
    expect(comm.items.single.nsfw, isTrue);
    final following = parsePicartoFollowingFeed({
      'following': [
        {
          'name': 'Chan',
          'online': true,
          'image_thumbnail': 'https://x/live.jpg',
          'avatar': 'https://x/a.jpg',
        },
      ],
    });
    expect(following.items.single.authorName, 'Chan');
    expect(following.items.single.tags, contains('following'));
  });

  test('§697 Twitch/Kick follow writes use HAR routes', () async {
    final twitchAdapter = _Adapter('{"data":{}}');
    await streamingSetFollow(
      const StreamingSource(
        name: 'Twitch',
        kind: StreamingSourceKind.twitch,
        baseUrl: 'https://twitch.tv',
        secret: 'tok',
        authKind: 'oauth',
      ),
      const StreamingEntry(
        title: 'Chan',
        url: 'https://twitch.tv/chan',
        creatorId: '42',
      ),
      follow: true,
      dio: Dio()..httpClientAdapter = twitchAdapter,
    );
    expect(
      twitchAdapter.requests.single.uri.toString(),
      'https://gql.twitch.tv/gql',
    );
    expect(
      jsonEncode(twitchAdapter.requests.single.data),
      contains('FollowButton_FollowUser'),
    );

    final kickAdapter = _Adapter('{"status":true}');
    await streamingSetFollow(
      const StreamingSource(
        name: 'Kick',
        kind: StreamingSourceKind.kick,
        baseUrl: 'https://kick.com',
        secret: 'tok',
      ),
      const StreamingEntry(
        title: 'Chan',
        url: 'https://kick.com/chan',
        creatorId: 'chan',
      ),
      follow: false,
      dio: Dio()..httpClientAdapter = kickAdapter,
    );
    expect(kickAdapter.requests.single.method, 'DELETE');
    expect(
      kickAdapter.requests.single.uri.path,
      '/api/v2/channels/chan/follow',
    );
  });

  test('§697 Hentai Haven like/follow/favourites', () async {
    final adapter = _Adapter('{"success":true,"data":[]}');
    const source = StreamingSource(
      name: 'Hentai Haven',
      kind: StreamingSourceKind.hentaiHaven,
      baseUrl: 'https://hentaihaven.xxx',
      username: 'me',
      secret: 'sess=abc',
      authKind: 'web',
      nsfw: true,
    );
    await hentaiHavenSetAction(
      source,
      id: '94773',
      term: false,
      like: true,
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(adapter.requests.single.uri.path, '/api/v1/rulevideo/action');
    expect(adapter.requests.single.data, {'i': '94773', 'action': 1});
    final favs = parseHentaiHavenFavourites({
      'data': [
        {
          'ID': 8314,
          'name': 'Title',
          'slug': 'title',
          'thumbnail': 'images/x.jpg',
        },
      ],
    }, source);
    expect(favs.single.originId, '8314');
    expect(favs.single.url, contains('/watch/title/'));
    expect(streamingModesFor(source), contains(StreamingBrowseMode.follows));
  });

  test('§697 MangaDex follows query/auth matrix', () {
    expect(mangaDexSearchQuery('follows:').follows, isTrue);
    expect(mangaDexSearchQuery('fav:me').follows, isTrue);
    expect(sourceGuestAllowed('https://mangadex.org'), isTrue);
    expect(sourceWebsiteSessionOnly('https://mangadex.org'), isTrue);
    expect(sourceOffersApiKeyField('https://mangadex.org'), isFalse);
  });

  test('§697 E-Hentai favourites listing already wired', () {
    expect(ehentaiSearchQuery('fav:me').path, '/favorites.php');
  });
}
