import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

const String _chapterA = '11111111-1111-4111-8111-111111111111';
const String _chapterB = '22222222-2222-4222-8222-222222222222';
const String _chapterC = '33333333-3333-4333-8333-333333333333';
const String _mangaA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const String _mangaB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

Map<String, dynamic> _manga(String id, String title) => {
  'id': id,
  'type': 'manga',
  'attributes': {
    'title': {'en': title},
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
      'id': 'cover-$id',
      'type': 'cover_art',
      'attributes': {'fileName': 'cover.jpg'},
    },
    {
      'id': 'author-1',
      'type': 'author',
      'attributes': {'name': 'Okami Fan'},
    },
  ],
};

Map<String, dynamic> _chapter(String id, String mangaId, String number) => {
  'id': id,
  'type': 'chapter',
  'attributes': {
    'volume': '1',
    'chapter': number,
    'title': 'Chapter $number title',
    'translatedLanguage': 'en',
    'pages': 2,
    'publishAt': '2026-12-03T10:00:00+00:00',
    'readableAt': '2026-12-03T10:00:00+00:00',
  },
  'relationships': [
    {'id': mangaId, 'type': 'manga'},
    {
      'id': 'group-1',
      'type': 'scanlation_group',
      'attributes': {'name': 'Wolves Scan'},
    },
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
    switch (options.uri.path) {
      case '/chapter':
        // API order differs from stored history order.
        return _json({
          'result': 'ok',
          'data': [
            _chapter(_chapterC, _mangaA, '1'),
            _chapter(_chapterA, _mangaA, '2'),
            _chapter(_chapterB, _mangaB, '1'),
          ],
          'limit': 3,
          'offset': 0,
          'total': 3,
        });
      case '/manga':
        return _json({
          'result': 'ok',
          'data': [
            _manga(_mangaB, 'Second Manga'),
            _manga(_mangaA, 'First Manga'),
          ],
          'limit': 100,
          'offset': 0,
          'total': 2,
        });
      case '/manga/read':
        return _json({
          'result': 'ok',
          'data': {
            _mangaA: [_chapterA],
          },
        });
      case '/chapter/$_chapterA':
        return _json({'data': _chapter(_chapterA, _mangaA, '2')});
      case '/manga/$_mangaA':
        return _json({'data': _manga(_mangaA, 'First Manga')});
      case '/at-home/server/$_chapterA':
        return _json({
          'baseUrl': 'https://node.example',
          'chapter': {
            'hash': 'hash858',
            'data': ['1.jpg', '2.jpg'],
            'dataSaver': ['1s.jpg'],
          },
        });
      default:
        return _json({'result': 'ok', 'data': <Object>[]});
    }
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('§858 MangaDex History from HAR', () {
    test('local ids: newest first, deduped, UUID only, capped', () {
      expect(
        mangaDexHistoryChapterIdsWith(const [
          _chapterB,
          _chapterA,
          'not-a-uuid',
        ], chapterId: _chapterA),
        [_chapterA, _chapterB],
      );
      expect(
        mangaDexHistoryChapterIdsWith(const [_chapterB], chapterId: 'nope'),
        [_chapterB],
      );
    });

    test('resolves chapter/manga/read in stored order', () async {
      final _Fake fake = _Fake();
      final Dio dio = Dio()..httpClientAdapter = fake;
      final List<Post> posts = await mangaDexHistoryPosts(
        dio,
        chapterIds: const [_chapterA, _chapterB, _chapterC],
        preferredLanguage: 'en',
        bearerToken: 'test-token',
      );
      expect(posts, hasLength(3));
      expect(posts[0].description, contains('Chapter 2'));
      expect(posts[0].description, contains('First Manga'));
      expect(posts[0].description, contains('Read on MangaDex'));
      expect(posts[1].description, contains('Second Manga'));
      expect(posts[1].description, isNot(contains('Read on MangaDex')));
      expect(posts[2].description, contains('Chapter 1'));
      expect(posts[0].preview, contains('/covers/$_mangaA/cover.jpg'));

      final RequestOptions chapterReq = fake.requests.firstWhere(
        (r) => r.uri.path == '/chapter',
      );
      expect(chapterReq.queryParameters['ids[]'], [
        _chapterA,
        _chapterB,
        _chapterC,
      ]);
      expect(chapterReq.queryParameters['limit'], 3);
      expect(chapterReq.queryParameters['includes[]'], [
        'user',
        'scanlation_group',
      ]);
      expect(chapterReq.queryParameters['order[readableAt]'], 'desc');

      final RequestOptions readReq = fake.requests.firstWhere(
        (r) => r.uri.path == '/manga/read',
      );
      expect(readReq.queryParameters['ids[]'], [_mangaA, _mangaB]);
      expect(readReq.queryParameters['grouped'], 'true');
      expect(readReq.headers['Authorization'], 'Bearer test-token');
    });

    test('guest history never asks manga/read', () async {
      final _Fake fake = _Fake();
      final Dio dio = Dio()..httpClientAdapter = fake;
      final List<Post> posts = await mangaDexHistoryPosts(
        dio,
        chapterIds: const [_chapterB],
        preferredLanguage: 'en',
      );
      expect(posts, hasLength(1));
      expect(fake.requests.where((r) => r.uri.path == '/manga/read'), isEmpty);
    });

    test('reading a chapter records it; reopening moves it front', () async {
      SharedPreferences.setMockInitialValues({
        mangaDexHistoryPrefsKey: [_chapterB],
      });
      mangaDexHistoryResetForTest();
      expect(await mangaDexHistoryChapterIds(), [_chapterB]);

      final _Fake fake = _Fake();
      final Dio dio = Dio()..httpClientAdapter = fake;
      final List<Post> pages = await mangaDexChapterPages(
        dio,
        _chapterA,
        preferredLanguage: 'en',
      );
      expect(pages, hasLength(2));
      expect(await mangaDexHistoryChapterIds(), [_chapterA, _chapterB]);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(mangaDexHistoryPrefsKey), [
        _chapterA,
        _chapterB,
      ]);

      await mangaDexRecordHistoryChapter(_chapterB);
      expect(await mangaDexHistoryChapterIds(), [_chapterB, _chapterA]);
      // Cached bundle reopen still counts as reading.
      await mangaDexChapterPages(dio, _chapterA, preferredLanguage: 'en');
      expect(await mangaDexHistoryChapterIds(), [_chapterA, _chapterB]);
    });
  });
}
