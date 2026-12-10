import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DeviantArt followed entries', () {
    test('journal and status wrappers unwrap to one shape', () {
      final journal = deviantArtEntryDeviation({
        'journal': {
          'url': 'https://www.deviantart.com/someone/journal/News-123',
          'title': 'News',
        },
      });
      expect(journal?['title'], 'News');
      final status = deviantArtEntryDeviation({
        'status': {
          'url': 'https://www.deviantart.com/someone/status-update/Hello-456',
          'body': '<p>Hello dragon</p>',
          'ts': 1765368000,
          'author': {'username': 'someone'},
        },
      });
      expect(status?['excerpt'], '<p>Hello dragon</p>');
      expect(status?['published_time'], 1765368000);
      expect(deviantArtEntryDeviation({'other': {}}), isNull);
    });

    test('entry converts to a Feeds card with exact link', () {
      final item = deviantArtEntryFeedItem({
        'url': 'https://www.deviantart.com/someone/journal/News-123',
        'title': 'News',
        'excerpt': '<p>Hello dragon</p>',
        'published_time': 1765368000,
        'author': {
          'username': 'someone',
          'usericon': 'https://example.com/avatar.png',
        },
      });
      expect(item?.title, 'News');
      expect(item?.link, contains('/journal/'));
      expect(item?.summary, contains('by someone'));
      expect(item?.summary, contains('Hello dragon'));
      expect(item?.feedUrl, deviantArtEntriesFeedUrl);
      expect(item?.published, isNotNull);
    });

    test('deviation converts to a Watch card with cover', () {
      final item = deviantArtDeviationFeedItem(
        {
          'url': 'https://www.deviantart.com/club/art/Dragon-789',
          'title': 'Dragon',
          'published_time': 1765368000,
          'is_mature': true,
          'is_ai_generated': true,
          'author': {
            'username': 'club',
            'type': 'group',
            'usericon': 'https://example.com/avatar.png',
          },
          'preview': {'src': 'https://example.com/preview.jpg'},
        },
        feedUrl: deviantArtGroupDeviationsFeedUrl,
        feedTitle: deviantArtGroupDeviationsFeedTitle,
      );
      expect(item?.imageUrl, 'https://example.com/preview.jpg');
      expect(item?.summary, contains('by club'));
      expect(item?.nsfw, isTrue);
      expect(item?.tags, contains('ai_generated'));
      expect(isDeviantArtWatchFeedUrl(deviantArtWatchAllFeedUrl), isTrue);
      expect(isDeviantArtWatchFeedUrl(deviantArtShopFeedUrl), isTrue);
      expect(isDeviantArtWatchFeedUrl(deviantArtGroupedArtistFeedUrl), isTrue);
      expect(isDeviantArtWatchFeedUrl(deviantArtJournalsFeedUrl), isTrue);
      expect(isDeviantArtWatchFeedUrl(deviantArtStatusFeedUrl), isTrue);
      expect(isDeviantArtWatchFeedUrl(deviantArtExclusivesFeedUrl), isTrue);
      expect(isDeviantArtWatchFeedUrl(deviantArtOriginalsFeedUrl), isTrue);
      expect(isDeviantArtWatchFeedUrl(deviantArtCraftsFeedUrl), isTrue);
      expect(isDeviantArtWatchFeedUrl(deviantArtMerchFeedUrl), isTrue);
      expect(
        isDeviantArtWatchFeedUrl(deviantArtPremiumDownloadsFeedUrl),
        isTrue,
      );
      expect(isDeviantArtWatchFeedUrl('https://example.com/feed'), isFalse);
    });

    test('deviations group by artist, newest first with counts', () {
      final stacks = deviantArtGroupDeviationsByArtist([
        {
          'url': 'https://www.deviantart.com/ana/art/New-1',
          'author': {'username': 'Ana'},
        },
        {
          'url': 'https://www.deviantart.com/bo/art/Dragon-2',
          'author': {'username': 'bo'},
        },
        {
          'url': 'https://www.deviantart.com/ana/art/Old-3',
          'author': {'username': 'ana'},
        },
        {'url': 'https://www.deviantart.com/x/art/Anon-4'},
      ]);
      expect(stacks.length, 3);
      expect(stacks.first.deviation['url'], contains('New-1'));
      expect(stacks.first.count, 2);
      expect(stacks[1].count, 1);
      expect(stacks.last.count, 1);
    });

    test('signed out fails honestly instead of an empty feed', () async {
      await expectLater(
        fetchDeviantArtEntriesFeed(headers: null),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      await expectLater(
        fetchDeviantArtWatchFeed(
          deviantArtGroupDeviationsFeedUrl,
          headers: null,
        ),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      await expectLater(
        fetchDeviantArtWatchFeed(deviantArtShopFeedUrl, headers: null),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      await expectLater(
        fetchDeviantArtWatchFeed(deviantArtGroupedArtistFeedUrl, headers: null),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      await expectLater(
        fetchDeviantArtWatchFeed(deviantArtExclusivesFeedUrl, headers: null),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      await expectLater(
        fetchDeviantArtWatchFeed(deviantArtOriginalsFeedUrl, headers: null),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      await expectLater(
        fetchDeviantArtWatchFeed(deviantArtCraftsFeedUrl, headers: null),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      await expectLater(
        fetchDeviantArtWatchFeed(deviantArtMerchFeedUrl, headers: null),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      await expectLater(
        fetchDeviantArtWatchFeed(
          deviantArtPremiumDownloadsFeedUrl,
          headers: null,
        ),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
    });
  });
}
