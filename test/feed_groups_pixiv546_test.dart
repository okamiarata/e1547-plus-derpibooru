import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/danbooru.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_recommendations.dart';
import 'package:e1547/studio/data/pixiv_feed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §544/§545: itch.io and Newgrounds feeds grouped in one
/// collapsible menu each, like SoFurry. §546: Pixiv feed
/// restricted work (133288022) showed Pixiv's unavailable
/// placeholder as its image.
void main() {
  test('§544 itch.io feeds are one group, fixed + resolvers', () {
    final List<FeedRecommendation> fixed = recommendedFeeds
        .where(isItchFeedRecommendation)
        .toList();
    expect(fixed.map((r) => r.name), [
      'itch.io Newest Games',
      'itch.io Featured Games',
      'itch.io Newest Tools',
      'itch.io Newest Comics',
      'itch.io Devlogs',
    ]);
    final List<FeedResolverRecommendation> resolvers =
        feedResolverRecommendations.where(isItchFeedResolver).toList();
    expect(resolvers.map((r) => r.name), [
      'itch.io user',
      'itch.io tag',
      'itch.io project devlog',
      'itch.io devlogs by classification',
    ]);
    // No other recommendation/resolver is grouped as itch.
    expect(
      recommendedFeeds.where(isGroupedFeedRecommendation).length,
      // §695: +6 Newgrounds (social + five RSS).
      fixed.length + 6,
    );
  });

  test('§545 Newgrounds feeds are one group', () {
    final List<FeedRecommendation> fixed = recommendedFeeds
        .where(isNewgroundsFeedRecommendation)
        .toList();
    expect(fixed.map((r) => r.name), [
      // §695: the social/user feed first, then the RSS five.
      'Newgrounds Social',
      'Newgrounds Weekly Top 10',
      'Newgrounds Site News',
      'Newgrounds Daily Top 5',
      'Newgrounds Latest Submissions',
      'Newgrounds Weekly Audio Top 5',
    ]);
    expect(fixed.every(isGroupedFeedRecommendation), isTrue);
  });

  Map<String, dynamic> stacc(String image, {int restrict = 1}) => {
    'stacc': {
      'timeline': {
        '100': {'class': 'status', 'id': '7'},
      },
      'status': {
        '7': {
          'id': '7',
          'type': 'add_illust',
          'post_user': '1348115',
          'ref_illust': '133288022',
        },
      },
      'illust': {
        '133288022': {
          'id': '133288022',
          'title': 'イシュタム',
          'x_restrict': restrict,
          'url': {'240': image},
        },
      },
      'user': {
        '1348115': {'id': '1348115', 'name': 'Ro_G'},
      },
    },
  };

  test('§546 unavailable placeholder never becomes the cover', () {
    final FeedItem item = pixivFeedItemsFromJson(
      stacc('https://s.pximg.net/common/images/limit_r18_360.png'),
    ).single;
    expect(item.imageUrl, isNull);
    expect(item.nsfw, isTrue);
    expect(item.link, 'https://www.pixiv.net/artworks/133288022');
    expect(
      isPixivPlaceholderImageUrl(
        'https://i.pximg.net/c/250x250_80_a2/img-master/img/'
        '2025/07/30/18/32/00/133288022_p0_square1200.jpg',
      ),
      isFalse,
    );
  });

  test('§546 signed detail enriches the real thumbnail', () async {
    final FeedItem item = pixivFeedItemsFromJson(
      stacc('https://s.pximg.net/common/images/limit_r18_360.png'),
    ).single;
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.uri.path, '/ajax/illust/133288022');
          handler.resolve(
            Response<String>(
              requestOptions: options,
              statusCode: 200,
              data: jsonEncode({
                'error': false,
                'body': {
                  'xRestrict': 1,
                  'urls': {
                    'small':
                        'https://i.pximg.net/c/540x540_70/img-master/img/'
                        '2025/07/30/18/32/00/133288022_p0_master1200.jpg',
                  },
                },
              }),
            ),
          );
        },
      ),
    );
    final List<FeedItem> enriched = await enrichPixivFeedThumbnails(
      [item],
      headers: {HttpHeaders.cookieHeader: 'PHPSESSID=4242_token'},
      dio: dio,
    );
    expect(enriched.single.imageUrl, contains('133288022_p0_master1200'));
    expect(enriched.single.nsfw, isTrue);

    // Guest: no session, no placeholder, honestly no image.
    final List<FeedItem> guest = await enrichPixivFeedThumbnails(
      [item],
      headers: null,
      dio: dio,
    );
    expect(guest.single.imageUrl, isNull);
  });

  test('§549 e621 503 is an honest retry message, not Dio raw', () {
    final String message = danbooruHonestErrorMessage('https://e621.net', 503);
    expect(message, contains('e621.net is down for maintenance'));
    expect(message, contains('HTTP 503'));
    expect(message, contains('try again'));
    expect(message, isNot(contains('DioException')));
    expect(
      danbooruHonestErrorMessage('e621.net', 429),
      contains('rate-limiting'),
    );
    expect(
      danbooruHonestErrorMessage('e621.net', null),
      contains('Could not reach e621.net'),
    );
  });
}
