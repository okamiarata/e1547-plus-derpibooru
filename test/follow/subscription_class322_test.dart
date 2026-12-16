import 'package:dio/dio.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§322 subscription classification', () {
    test('artists by prefix, pools by prefix, rest tags', () {
      expect(subscriptionClassOf('wolf'), SubscriptionClass.tags);
      expect(subscriptionClassOf('rating:s wolf'), SubscriptionClass.tags);
      expect(subscriptionClassOf('user:1311076570'), SubscriptionClass.artists);
      expect(subscriptionClassOf('uploader:okami'), SubscriptionClass.artists);
      expect(subscriptionClassOf('artist:okami'), SubscriptionClass.artists);
      expect(subscriptionClassOf('pool:123'), SubscriptionClass.pools);
      expect(subscriptionClassOf('parent:456'), SubscriptionClass.pools);
      // Unknown/legacy shapes fall back to Tags, never lost.
      expect(subscriptionClassOf('fav:okami'), SubscriptionClass.tags);
      expect(subscriptionClassOf(''), SubscriptionClass.tags);
    });

    test('counts partition every subscription exactly once', () {
      final List<String> all = [
        'wolf',
        'user:1',
        'uploader:a',
        'pool:2',
        'dragon',
        'weird:thing',
      ];
      int count(SubscriptionClass c) =>
          all.where((t) => subscriptionClassOf(t) == c).length;
      expect(count(SubscriptionClass.tags), 3);
      expect(count(SubscriptionClass.artists), 2);
      expect(count(SubscriptionClass.pools), 1);
      expect(
        count(SubscriptionClass.tags) +
            count(SubscriptionClass.artists) +
            count(SubscriptionClass.pools),
        all.length,
      );
    });

    test('adding in a class stores a shape that classifies back', () {
      expect(
        subscriptionValueForClass(SubscriptionClass.artists, 'okami'),
        'user:okami',
      );
      expect(
        subscriptionValueForClass(SubscriptionClass.pools, '123'),
        'pool:123',
      );
      expect(subscriptionValueForClass(SubscriptionClass.tags, 'wolf'), 'wolf');
      expect(subscriptionArtistName('user:1311076570'), '1311076570');
    });

    test('§452 combined artist+tags classifies and names', () {
      expect(
        subscriptionClassOf('artist:okami animated'),
        SubscriptionClass.artists,
      );
      expect(
        subscriptionClassOf('animated user:okami'),
        SubscriptionClass.artists,
      );
      expect(subscriptionClassOf('my little pony'), SubscriptionClass.tags);
      expect(subscriptionArtistName('artist:okami animated'), 'okami');
      expect(subscriptionArtistName('animated user:okami'), 'okami');
      expect(subscriptionArtistExtraTags('artist:okami animated'), 'animated');
      expect(subscriptionArtistExtraTags('animated user:okami'), 'animated');
      expect(subscriptionArtistExtraTags('user:okami'), '');
      expect(
        subscriptionValueForClass(SubscriptionClass.artists, 'okami animated'),
        'user:okami animated',
      );
    });
  });

  group('§321 artist follow support + display name', () {
    UserClient clientFor(String host) => UserClient(
      dio: Dio(),
      identity: Identity(id: 1, host: host, username: null, headers: null),
    );

    test('real Follow only on verified sources', () {
      expect(clientFor('pixiv.net').supportsArtistFollow, isTrue);
      expect(clientFor('bsky.app').supportsArtistFollow, isTrue);
      expect(clientFor('deviantart.com').supportsArtistFollow, isTrue);
      expect(clientFor('furaffinity.net').supportsArtistFollow, isTrue); // §329
      expect(clientFor('sofurry.com').supportsArtistFollow, isTrue); // §338
      expect(clientFor('e621.net').supportsArtistFollow, isFalse);
    });

    test('Pixiv numeric id header shows the real name', () {
      final User user = User(
        id: 1311076570,
        name: '1311076570',
        avatarId: null,
        about: null,
        stats: const UserStats(
          createdAt: null,
          levelString: 'Real Artist',
          favoriteCount: null,
          postUpdateCount: null,
          postUploadCount: null,
          forumPostCount: null,
          commentCount: null,
          poolUpdateCount: null,
          artistUpdateCount: null,
          wikiUpdateCount: null,
          noteUpdateCount: null,
          uploadKarma: null,
          uploadSlots: null,
          positiveFeedbackCount: null,
          neutralFeedbackCount: null,
          negativeFeedbackCount: null,
        ),
      );
      expect(userDisplayName(user), 'Real Artist');
    });
  });
}
