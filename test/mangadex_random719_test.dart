import 'package:e1547/post/data/mangadex.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/shared/data/mangadex.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §719 live GET /manga/random shape: data is one
  // manga object, not a list (mangadex.org/title/random
  // shows that single manga).
  const Map<String, dynamic> answer = {
    'result': 'ok',
    'response': 'entity',
    'data': {
      'id': 'manga-random-1',
      'type': 'manga',
      'attributes': {
        'title': {'en': 'Random Wolves'},
        'description': {'en': 'One manga at random.'},
        'contentRating': 'safe',
        'status': 'ongoing',
        'availableTranslatedLanguages': ['en', 'es-la'],
        'tags': [
          {
            'id': 'tag-action',
            'type': 'tag',
            'attributes': {
              'name': {'en': 'Action'},
              'group': 'genre',
            },
          },
        ],
      },
      'relationships': [
        {
          'id': 'author-1',
          'type': 'author',
          'attributes': {'name': 'Okami Arata'},
        },
        {
          'id': 'cover-1',
          'type': 'cover_art',
          'attributes': {'fileName': 'cover.jpg'},
        },
      ],
    },
  };

  test('§719 random answer is one manga post with its pool', () {
    final Post post = parseMangaDexRandomPost(answer, preferredLanguage: 'es')!;
    expect(post.description, contains('Random Wolves'));
    expect(post.description, contains('Source: MangaDex'));
    expect(post.preview, contains('cover.jpg'));
    expect(post.pools, [mangaDexPoolId('manga-random-1', 'es-la')]);
    expect(post.rating, Rating.s);
  });

  test('§719 empty random answer is null, never a fake manga', () {
    expect(
      parseMangaDexRandomPost(const {
        'result': 'ok',
        'data': <String, dynamic>{},
      }, preferredLanguage: 'en'),
      isNull,
    );
    expect(parseMangaDexRandomPost(null, preferredLanguage: 'en'), isNull);
  });

  test('§719 NSFW hidden never asks explicit ratings', () {
    expect(mangaDexRandomContentRatings(nsfwHidden: true), [
      'safe',
      'suggestive',
    ]);
    expect(
      mangaDexRandomContentRatings(nsfwHidden: false),
      containsAll(['safe', 'suggestive', 'erotica', 'pornographic']),
    );
  });
}
