import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §682 MangaDex pool chapters (Okami 2026-12-18): 1282
/// chapters, same cover, manga title on every tile, no
/// chapter number. Label first, badge, scanlator+date
/// subtitle, first-page preview; pool language chooser
/// preferred by locale.
Map<String, dynamic> _manga() => {
  'id': 'manga-682',
  'attributes': {
    'title': {'en': 'You Shou Yan'},
    'availableTranslatedLanguages': ['ja', 'en', 'es-la'],
    'contentRating': 'safe',
  },
  'relationships': [
    {
      'type': 'cover_art',
      'attributes': {'fileName': 'cover.jpg'},
    },
    {
      'type': 'author',
      'attributes': {'name': 'Author A'},
    },
  ],
};

Map<String, dynamic> _chapter(String id, String? number) => {
  'id': id,
  'attributes': {
    'volume': '2',
    'chapter': number,
    'title': 'The Start',
    'translatedLanguage': 'en',
    'pages': 12,
    'publishAt': '2026-12-03T10:00:00+00:00',
  },
  'relationships': [
    {
      'type': 'scanlation_group',
      'attributes': {'name': 'Lobitos Scan'},
    },
  ],
};

class _AtHome implements HttpClientAdapter {
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return ResponseBody.fromString(
      jsonEncode({
        'baseUrl': 'https://node.example',
        'chapter': {
          'hash': 'hash682',
          'data': ['1.jpg', '2.jpg'],
          'dataSaver': ['1s.jpg', '2s.jpg'],
        },
      }),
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
  test('chapter label first, badge, subtitle, tags', () {
    final Post chapter = mangaDexPostFromChapter(
      _chapter('chapter-682', '12.5'),
      manga: _manga(),
      preferredLanguage: 'en',
    )!;
    expect(
      chapter.description.split('\n').first,
      'Vol. 2 — Chapter 12.5 — The Start',
    );
    expect(chapter.description, contains('You Shou Yan'));
    expect(mangaDexChapterBadge(_chapter('x', '12.5')), 'Vol. 2 · Ch. 12.5');
    expect(mangaDexChapterBadgeFromPost(chapter), 'Vol. 2 · Ch. 12.5');
    expect(mangaDexChapterTileSubtitle(chapter), 'lobitos scan · 2026-12-03');
    expect(chapter.tags['general'], contains('chapter:12.5'));
    expect(chapter.tags['general'], contains('volume:2'));
    expect(isMangaDexChapterPost(chapter), isTrue);
  });

  test('oneshot badge', () {
    final Post chapter = mangaDexPostFromChapter(
      _chapter('chapter-oneshot', null),
      manga: _manga(),
      preferredLanguage: 'en',
    )!;
    expect(mangaDexChapterBadgeFromPost(chapter), 'Vol. 2 · Oneshot');
  });

  test('first page preview data-saver, cached', () async {
    final _AtHome adapter = _AtHome();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final Post chapter = mangaDexPostFromChapter(
      _chapter('chapter-preview', '1'),
      manga: _manga(),
      preferredLanguage: 'en',
    )!;
    expect(
      await mangaDexFirstPagePreview(dio, chapter),
      'https://node.example/data-saver/hash682/1s.jpg',
    );
    expect(
      await mangaDexFirstPagePreview(dio, chapter),
      'https://node.example/data-saver/hash682/1s.jpg',
    );
    expect(adapter.calls, 1);
  });

  test('external chapter keeps cover, no preview ask', () async {
    final _AtHome adapter = _AtHome();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final Map<String, dynamic> external = _chapter('chapter-ext', '3');
    (external['attributes'] as Map<String, dynamic>)['externalUrl'] =
        'https://example.com/chapter';
    final Post chapter = mangaDexPostFromChapter(
      external,
      manga: _manga(),
      preferredLanguage: 'en',
    )!;
    expect(await mangaDexFirstPagePreview(dio, chapter), isNull);
    expect(adapter.calls, 0);
  });

  test('picarto gallery videos parse, help honest', () {
    final List<Post> videos = picartoPostsFromChannelVideos([
      {
        'title': 'Drawing wolves',
        'file': 'https://example.com/v.mp4',
        'duration': 3600,
        'views': 42,
        'adult': false,
        'timestamp': '2026-12-01T10:00:00Z',
      },
      {'title': 'No file'},
    ], 'KDhynamo');
    expect(videos, hasLength(1));
    expect(videos.single.ext, 'mp4');
    expect(videos.single.uploaderName, 'KDhynamo');
    expect(picartoChannelFromTags('user:KDhynamo rating:s'), 'KDhynamo');
    expect(picartoSearchWords('wolves user:x -tag'), 'wolves');
    expect(picartoGalleryHelp, contains('HAR'));
    expect(isPicartoHost('https://picarto.tv'), isTrue);
  });

  test('detail sidebar inset clears app bar on tablet', () {
    expect(postDetailSideBarTopInset(48), 48 + defaultAppBarHeight + 8);
    expect(postDetailSideBarTopInset(48), greaterThan(56));
  });

  test('pool languages preferred by locale first', () {
    expect(mangaDexAvailableLanguages(_manga(), 'es'), ['es-la', 'en', 'ja']);
    expect(mangaDexPoolLanguage(_manga(), 'es'), 'es-la');
    expect(mangaDexPoolLanguage(_manga(), 'en'), 'en');
  });
}
