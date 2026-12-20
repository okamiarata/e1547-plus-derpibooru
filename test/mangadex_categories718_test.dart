import 'package:e1547/post/data/mangadex.dart';
import 'package:e1547/post/data/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §718 live GET /manga/tag shape.
  const Map<String, dynamic> tags = {
    'result': 'ok',
    'data': [
      {
        'id': 'id-thriller',
        'type': 'tag',
        'attributes': {
          'name': {'en': 'Thriller'},
          'group': 'genre',
        },
      },
      {
        'id': 'id-action',
        'type': 'tag',
        'attributes': {
          'name': {'en': 'Action'},
          'group': 'genre',
        },
      },
      {
        'id': 'id-academy',
        'type': 'tag',
        'attributes': {
          'name': {'en': 'School Life'},
          'group': 'theme',
        },
      },
      {
        'id': 'id-oneshot',
        'type': 'tag',
        'attributes': {
          'name': {'en': 'Oneshot'},
          'group': 'format',
        },
      },
      {
        'id': 'id-gore',
        'type': 'tag',
        'attributes': {
          'name': {'en': 'Gore'},
          'group': 'content',
        },
      },
      {
        'id': 'id-sexual-violence',
        'type': 'tag',
        'attributes': {
          'name': {'en': 'Sexual Violence'},
          'group': 'content',
        },
      },
      {
        'id': 'id-action-dup',
        'type': 'tag',
        'attributes': {
          'name': {'en': 'Action'},
          'group': 'genre',
        },
      },
      {
        'id': 'id-unknown',
        'type': 'tag',
        'attributes': {
          'name': {'en': 'Mystery Group'},
          'group': 'other',
        },
      },
    ],
  };

  test('§718 same categories plus Content, alphabetical', () {
    final List<MangaDexCategory> categories = parseMangaDexCategories(tags);
    expect(categories.map((c) => c.name), [
      'Action',
      'Thriller',
      'School Life',
      'Oneshot',
      'Gore',
      'Sexual Violence',
    ]);
    expect(MangaDexCategoryGroup.values.map((g) => g.label), [
      'Genres',
      'Themes',
      'Formats',
      'Content',
    ]);
    expect(categories.first.query, 'genre:Action');
    expect(categories[2].query, 'theme:School_Life');
    expect(categories[3].query, 'format:Oneshot');
    expect(categories.last.query, 'content:Sexual_Violence');
    expect(parseMangaDexCategories(null), isEmpty);
  });

  test('§718 category queries parse to tag names', () {
    expect(mangaDexSearchQuery('genre:Action').tagNames, ['Action']);
    expect(mangaDexSearchQuery('theme:School_Life').tagNames, ['School Life']);
    expect(mangaDexSearchQuery('format:Oneshot').tagNames, ['Oneshot']);
    expect(mangaDexSearchQuery('content:Sexual_Violence').tagNames, [
      'Sexual Violence',
    ]);
  });

  test('§718 cover from most recent manga of category', () {
    Map<String, dynamic> manga(String id, String title, String? cover) => {
      'id': id,
      'attributes': {
        'title': {'en': title},
        'contentRating': 'safe',
        'availableTranslatedLanguages': ['en'],
      },
      'relationships': [
        if (cover != null)
          {
            'id': 'cover-$id',
            'type': 'cover_art',
            'attributes': {'fileName': cover},
          },
      ],
    };
    // Newest-chapter order: first row has no cover,
    // second lends its cover and title.
    final List<Post> posts = [
      mangaDexPostFromManga(
        manga('m1', 'Newest No Cover', null),
        preferredLanguage: 'en',
      )!,
      mangaDexPostFromManga(
        manga('m2', 'Recent With Cover', 'abc.jpg'),
        preferredLanguage: 'en',
      )!,
    ];
    final MangaDexCategoryCover? cover = mangaDexCategoryCoverFromPosts(posts);
    expect(cover?.title, 'Recent With Cover');
    expect(
      cover?.cover,
      'https://uploads.mangadex.org/covers/m2/abc.jpg.256.jpg',
    );
    expect(mangaDexCategoryCoverFromPosts(const []), isNull);
  });
}
