import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§714 MangaDex Library status', () {
    test('categories in Okami order with API values', () {
      expect(MangaLibraryStatus.values.map((status) => status.label), [
        'None',
        'Reading',
        'On Hold',
        'Dropped',
        'Plan to read',
        'Completed',
        'Re-Reading',
      ]);
      expect(MangaLibraryStatus.values.map((status) => status.apiValue), [
        null,
        'reading',
        'on_hold',
        'dropped',
        'plan_to_read',
        'completed',
        're_reading',
      ]);
    });

    test('statuses map parses, unknown dropped', () {
      final statuses = mangaDexLibraryStatusesFromJson({
        'result': 'ok',
        'statuses': {
          'a': 'reading',
          'b': 'on_hold',
          'c': 'plan_to_read',
          'd': 're_reading',
          'e': 'bogus',
        },
      });
      expect(statuses, {
        'a': MangaLibraryStatus.reading,
        'b': MangaLibraryStatus.onHold,
        'c': MangaLibraryStatus.planToRead,
        'd': MangaLibraryStatus.reReading,
      });
    });

    test('None is followed without assigned status', () {
      final statuses = {
        'a': MangaLibraryStatus.reading,
        'c': MangaLibraryStatus.completed,
      };
      expect(
        mangaDexLibraryIdsFor(
          MangaLibraryStatus.none,
          statuses: statuses,
          followedIds: ['a', 'b', 'c', 'd'],
        ),
        ['b', 'd'],
      );
      expect(
        mangaDexLibraryIdsFor(
          MangaLibraryStatus.completed,
          statuses: statuses,
          followedIds: const [],
        ),
        ['c'],
      );
    });
    test('guest local rows round-trip and move', () {
      var rows = mangaLibraryLocalRowsWith(
        const [],
        mangaId: 'a',
        status: MangaLibraryStatus.reading,
      );
      rows = mangaLibraryLocalRowsWith(
        rows,
        mangaId: 'b',
        status: MangaLibraryStatus.none,
      );
      rows = mangaLibraryLocalRowsWith(
        rows,
        mangaId: 'a',
        status: MangaLibraryStatus.completed,
      );
      expect(mangaLibraryLocalStatuses(rows), {
        'b': MangaLibraryStatus.none,
        'a': MangaLibraryStatus.completed,
      });
      expect(
        mangaLibraryLocalStatuses(
          mangaLibraryLocalRowsWithout(rows, mangaId: 'a'),
        ),
        {'b': MangaLibraryStatus.none},
      );
      expect(mangaLibraryLocalStatuses(['bogus|x', 'reading|']), isEmpty);
    });
    test('ToonKotsu categories exact, All and Liked views', () {
      expect(ToonkotsuLibraryStatus.values.map((status) => status.label), [
        'All',
        'Reading',
        'Plan to read',
        'Completed',
        'Dropped',
        'Liked',
      ]);
      var rows = toonkotsuLibraryRowsWith(
        const [],
        code: 'w1',
        title: 'One',
        status: ToonkotsuLibraryStatus.reading,
      );
      rows = toonkotsuLibraryRowsWith(
        rows,
        code: 'w2',
        title: 'Two',
        liked: true,
      );
      rows = toonkotsuLibraryRowsWith(
        rows,
        code: 'w1',
        title: 'One',
        liked: true,
      );
      expect(
        toonkotsuLibraryRowsFor(ToonkotsuLibraryStatus.all, rows).length,
        2,
      );
      expect(
        toonkotsuLibraryRowsFor(
          ToonkotsuLibraryStatus.reading,
          rows,
        ).single.code,
        'w1',
      );
      expect(
        toonkotsuLibraryRowsFor(
          ToonkotsuLibraryStatus.liked,
          rows,
        ).map((row) => row.code),
        ['w2', 'w1'],
      );
      expect(
        toonkotsuLibraryRowsFor(ToonkotsuLibraryStatus.dropped, rows),
        isEmpty,
      );
    });
    test('Following feed rows dedupe and sort newest first', () {
      Map<String, dynamic> chapter(String id, String publishAt) => {
        'id': id,
        'attributes': {
          'chapter': '1',
          'volume': '1',
          'title': 'Start',
          'translatedLanguage': 'en',
          'pages': 10,
          'publishAt': publishAt,
        },
        'relationships': [
          {'id': 'm1', 'type': 'manga'},
          {
            'id': 'g1',
            'type': 'scanlation_group',
            'attributes': {'name': 'Group'},
          },
        ],
      };
      final posts = mangaDexFeedPostsFromRows(
        [
          chapter('c1', '2026-12-01T00:00:00+00:00'),
          chapter('c2', '2026-12-10T00:00:00+00:00'),
          chapter('c2', '2026-12-10T00:00:00+00:00'),
        ],
        mangaById: {
          'm1': {
            'id': 'm1',
            'attributes': {
              'title': {'en': 'Manga One'},
              'contentRating': 'safe',
            },
            'relationships': const [],
          },
        },
        preferredLanguage: 'en',
      );
      expect(posts.length, 2);
      expect(posts.first.createdAt.day, 10);
      expect(posts.last.createdAt.day, 1);
    });
  });
}
