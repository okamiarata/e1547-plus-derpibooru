import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §672 MangaDex pool No posts (Mimi English 270 posts,
/// Okami 2026-12-17): pool listed chapters but byIds had
/// no MangaDex branch, so the pool page resolved nothing.
void main() {
  test('parsed chapter is a known post for pool byIds', () {
    final Map<String, dynamic> manga = {
      'id': 'manga-uuid',
      'attributes': {
        'title': {'en': 'Mimi'},
        'availableTranslatedLanguages': ['en'],
        'contentRating': 'safe',
      },
      'relationships': [],
    };
    final Post? chapter = mangaDexPostFromChapter(
      {
        'id': 'chapter-uuid',
        'attributes': {'chapter': '1', 'translatedLanguage': 'en', 'pages': 12},
        'relationships': [
          {
            'type': 'scanlation_group',
            'attributes': {'name': 'Group A'},
          },
        ],
      },
      manga: manga,
      preferredLanguage: 'en',
    );
    expect(chapter, isNotNull);
    registerMangaDexKnownPost(chapter!);
    expect(mangaDexKnownPost(chapter.id)?.id, chapter.id);
    expect(chapter.description, contains('Scanlation by Group A'));
    expect(chapter.relationships.children, hasLength(11));
  });
}
