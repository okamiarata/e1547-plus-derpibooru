import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§702 ToonKotsu browse row cover filename + adult flag', () {
    final Post? post = toonkotsuPostFromSeries({
      'id': 'wwzq61b2n',
      'title': 'Blue Lock',
      'cover': 'abc.jpg',
      'rating': 7.84,
      'authors': ['A'],
      'tagNames': ['Action'],
    });
    expect(
      post!.preview,
      'https://img.toonkotsu.com/api/cover/wwzq61b2n/abc.jpg?s=512',
    );
    expect(post.score, 78);
    final Post? adult = toonkotsuPostFromSeries({
      'id': 'we8qss3ra',
      'title': 'X',
      'cover': 'x.jpg',
      'adult': true,
      'porn': true,
    });
    expect(adult!.rating, Rating.e);
  });

  test('§702 MangaDex chapter vision uses first page, not cover', () {
    final Post? post = mangaDexPostFromChapter(
      {
        'id': 'ch1',
        'attributes': {'chapter': '1', 'translatedLanguage': 'en', 'pages': 3},
        'relationships': <Object?>[],
      },
      manga: {
        'id': 'm1',
        'attributes': {
          'title': {'en': 'Manga'},
          'contentRating': 'safe',
        },
        'relationships': [
          {
            'type': 'cover_art',
            'attributes': {'fileName': 'cover.jpg'},
          },
        ],
      },
      preferredLanguage: 'en',
      pageUrls: const ['https://example.com/p1.jpg'],
    );
    expect(post!.file, 'https://example.com/p1.jpg');
    expect(post.sample, 'https://example.com/p1.jpg');
    expect(post.preview, 'https://example.com/p1.jpg');
  });
}
