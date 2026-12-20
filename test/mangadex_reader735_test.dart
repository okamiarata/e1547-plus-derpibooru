import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _manga() => {
  'id': 'manga-735',
  'type': 'manga',
  'attributes': {
    'title': {'en': 'Reader Wolves'},
    'description': {'en': 'A tale.'},
    'contentRating': 'safe',
    'status': 'ongoing',
    'availableTranslatedLanguages': ['en'],
    'createdAt': '2026-12-01T10:00:00+00:00',
    'updatedAt': '2026-12-02T10:00:00+00:00',
    'tags': <Object>[],
  },
  'relationships': [
    {
      'id': 'cover-1',
      'type': 'cover_art',
      'attributes': {'fileName': 'cover.jpg'},
    },
  ],
};

Map<String, dynamic> _chapter() => {
  'id': 'chapter-735',
  'type': 'chapter',
  'attributes': {
    'volume': '1',
    'chapter': '1',
    'title': 'Start',
    'translatedLanguage': 'en',
    'pages': 30,
    'publishAt': '2026-12-03T10:00:00+00:00',
  },
  'relationships': [
    {'id': 'manga-735', 'type': 'manga'},
  ],
};

class _Fake implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  ResponseBody _json(Object body) => ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String path = options.uri.path;
    if (path == '/chapter/chapter-735') {
      return _json({'data': _chapter()});
    }
    if (path == '/manga/manga-735') return _json({'data': _manga()});
    if (path == '/at-home/server/chapter-735') {
      return _json({
        'baseUrl': 'https://node.example',
        'chapter': {
          'hash': 'hash735',
          'data': [for (int i = 1; i <= 30; i++) '$i.jpg'],
          'dataSaver': ['1s.jpg'],
        },
      });
    }
    return _json({'errors': []});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('§735 MangaDex reader pages', () {
    test('one bundle resolves every page, then cache', () async {
      final _Fake fake = _Fake();
      final Dio dio = Dio()..httpClientAdapter = fake;
      mangaDexPostFromChapter(
        _chapter(),
        manga: _manga(),
        preferredLanguage: 'en',
      );

      final List<Post> pages = await mangaDexChapterPages(
        dio,
        'chapter-735',
        preferredLanguage: 'en',
      );
      expect(pages, hasLength(30));
      expect(pages.first.file, 'https://node.example/data/hash735/1.jpg');
      expect(pages.last.file, 'https://node.example/data/hash735/30.jpg');
      // chapter + manga + at-home exactly once for 30 pages.
      expect(fake.requests, hasLength(3));
      expect(
        fake.requests.where((r) => r.uri.path.contains('at-home')),
        hasLength(1),
      );
      // Every page registered: pool byIds serves instantly.
      for (final Post page in pages) {
        expect(mangaDexKnownPost(page.id)?.file, page.file);
      }

      // Page detail + reopening reuse the bundle: no
      // per-page chapter/manga/at-home storm.
      final Post page = await mangaDexSubmission(
        dio,
        mangaDexPagePostId('chapter-735', 17),
        preferredLanguage: 'en',
      );
      expect(page.file, 'https://node.example/data/hash735/17.jpg');
      final List<Post> again = await mangaDexChapterPages(
        dio,
        'chapter-735',
        preferredLanguage: 'en',
      );
      expect(again, hasLength(30));
      expect(fake.requests, hasLength(3));
    });
  });
}
