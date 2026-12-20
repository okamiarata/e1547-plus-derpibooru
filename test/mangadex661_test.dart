import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/post/widget/detail/widget/likes.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _manga({
  String rating = 'safe',
  List<String> languages = const ['en', 'es-la', 'ja'],
}) => {
  'id': 'manga-1',
  'type': 'manga',
  'attributes': {
    'title': {'en': 'Snow Wolves', 'es': 'Lobos de nieve'},
    'description': {'en': 'A winter tale.', 'es': 'Un cuento de invierno.'},
    'contentRating': rating,
    'status': 'ongoing',
    'availableTranslatedLanguages': languages,
    'createdAt': '2026-12-01T10:00:00+00:00',
    'updatedAt': '2026-12-02T10:00:00+00:00',
    'tags': [
      {
        'id': 'tag-1',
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
};

Map<String, dynamic> _chapter(
  String id,
  String number, {
  String language = 'es-la',
  String group = 'Lobitos Scan',
  int pages = 3,
}) => {
  'id': id,
  'type': 'chapter',
  'attributes': {
    'volume': '1',
    'chapter': number,
    'title': 'Start',
    'translatedLanguage': language,
    'pages': pages,
    'publishAt': '2026-12-03T10:00:00+00:00',
  },
  'relationships': [
    {
      'id': 'group-1',
      'type': 'scanlation_group',
      'attributes': {'name': group},
    },
    {'id': 'manga-1', 'type': 'manga'},
  ],
};

class _FakeMangaDex implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  ResponseBody _json(Object body, {int status = 200}) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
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
    if (path == '/manga') {
      return _json({
        'data': [_manga()],
        'total': 1,
      });
    }
    if (path == '/manga/manga-1') {
      return _json({'data': _manga()});
    }
    if (path == '/manga/manga-1/feed') {
      return _json({
        'data': [
          _chapter('chapter-1', '1'),
          // Same chapter from another group: deduped.
          _chapter('chapter-1b', '1', group: 'Other Scan'),
          _chapter('chapter-2', '2'),
        ],
        'total': 3,
      });
    }
    if (path == '/chapter/chapter-1') {
      return _json({'data': _chapter('chapter-1', '1')});
    }
    if (path == '/at-home/server/chapter-1') {
      return _json({
        'baseUrl': 'https://node.example',
        'chapter': {
          'hash': 'hash1',
          'data': ['1.jpg', '2.jpg', '3.jpg'],
          'dataSaver': ['1s.jpg'],
        },
      });
    }
    if (path == '/manga/tag') {
      return _json({
        'data': [
          {
            'id': 'tag-1',
            'type': 'tag',
            'attributes': {
              'name': {'en': 'Action'},
              'group': 'genre',
            },
          },
        ],
      });
    }
    if (path == '/author') {
      return _json({
        'data': [
          {
            'id': 'author-1',
            'type': 'author',
            'attributes': {'name': 'Okami Arata'},
          },
        ],
      });
    }
    return _json({'errors': []}, status: 404);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_FakeMangaDex fake) =>
    Dio(BaseOptions(baseUrl: mangaDexHost))..httpClientAdapter = fake;

void main() {
  group('§661 MangaDex', () {
    test('preset is General, guest allowed, no heart §720', () {
      final SourcePreset preset = sourcePresets.firstWhere(
        (p) => p.name == 'MangaDex',
      );
      expect(preset.host, 'https://mangadex.org');
      expect(sourceCategoryForHost(preset.host), SourceCategory.general);
      expect(sourceGuestAllowed(preset.host), isTrue);
      // §720 supersedes §697 heart=follow: MangaDex has
      // no likes; Status button instead, Bookmarks stays.
      expect(supportsPostFavorite(preset.host), isFalse);
      expect(isMangaDexHost('https://www.mangadex.org/title/x'), isTrue);
    });

    test('preferred language follows app locale EN/ES', () {
      expect(mangaDexPreferredLanguage('en'), 'en');
      expect(mangaDexPreferredLanguage('es'), 'es');
      expect(mangaDexPreferredLanguage('fr'), 'en');
      expect(mangaDexLanguageVariants('es'), ['es', 'es-la']);
      // Spanish app: es-la satisfies the pool language.
      expect(mangaDexPoolLanguage(_manga(), 'es'), 'es-la');
      expect(mangaDexPoolLanguage(_manga(), 'en'), 'en');
      expect(mangaDexPoolLanguage(_manga(languages: ['ja']), 'es'), 'ja');
    });

    test('manga post: cover, artist, tags, rating, pool', () {
      final Post post = mangaDexPostFromManga(
        _manga(rating: 'erotica'),
        preferredLanguage: 'es',
      )!;
      expect(post.description, contains('Lobos de nieve'));
      expect(post.description, contains('Source: MangaDex'));
      expect(post.uploaderName, 'Okami Arata');
      expect(post.tags['artist'], ['okami_arata']);
      expect(post.tags['genre'], ['action']);
      expect(post.rating, Rating.e);
      expect(post.preview, contains('cover.jpg.256.jpg'));
      expect(post.pools, [mangaDexPoolId('manga-1', 'es-la')]);
      expect(mangaDexRating('safe'), Rating.s);
      expect(mangaDexRating('suggestive'), Rating.q);
      expect(mangaDexRating('pornographic'), Rating.e);
    });

    test('search query: title, artist, tag, lang, rating', () {
      final MangaDexSearchQuery q = mangaDexSearchQuery(
        'snow artist:Okami_Arata tag:action -horror lang:es rating:safe',
      );
      expect(q.title, 'snow');
      expect(q.author, 'Okami Arata');
      expect(q.tagNames, ['action']);
      expect(q.excludedTagNames, ['horror']);
      expect(q.language, 'es');
      expect(q.rating, 'safe');
    });

    test('search page sends guest API params, no auth', () async {
      final _FakeMangaDex fake = _FakeMangaDex();
      final List<Post> posts = await mangaDexSearchPage(
        _dio(fake),
        query: mangaDexSearchQuery('snow artist:Okami_Arata tag:action'),
        preferredLanguage: 'en',
      );
      expect(posts, hasLength(1));
      final RequestOptions search = fake.requests.lastWhere(
        (r) => r.uri.path == '/manga',
      );
      expect(search.uri.queryParameters['title'], 'snow');
      expect(search.headers.keys, isNot(contains('Authorization')));
      expect(search.uri.toString(), contains('api.mangadex.org'));
    });

    test('chapters dedupe, credit scanlator, children pages', () async {
      final _FakeMangaDex fake = _FakeMangaDex();
      final List<Post> chapters = await mangaDexChapters(
        _dio(fake),
        manga: _manga(),
        language: 'es',
        preferredLanguage: 'es',
      );
      expect(chapters, hasLength(2));
      expect(chapters.first.description, contains('Lobitos Scan'));
      expect(chapters.first.description, contains('MangaDex'));
      expect(chapters.first.tags['scanlator'], ['lobitos_scan']);
      expect(chapters.first.relationships.children, hasLength(2));
      final RequestOptions feed = fake.requests.lastWhere(
        (r) => r.uri.path.endsWith('/feed'),
      );
      expect(feed.uri.toString(), contains('translatedLanguage'));
      expect(feed.uri.toString(), contains('es-la'));
    });

    test('chapter detail resolves at-home pages, page child', () async {
      final _FakeMangaDex fake = _FakeMangaDex();
      mangaDexPostFromChapter(
        _chapter('chapter-1', '1'),
        manga: _manga(),
        preferredLanguage: 'es',
      );
      final Post chapter = await mangaDexSubmission(
        _dio(fake),
        mangaDexChapterPostId('chapter-1'),
        preferredLanguage: 'es',
      );
      expect(chapter.file, 'https://node.example/data/hash1/1.jpg');
      expect(chapter.relationships.children, hasLength(2));
      final Post page = await mangaDexSubmission(
        _dio(fake),
        mangaDexPagePostId('chapter-1', 2),
        preferredLanguage: 'es',
      );
      expect(page.file, 'https://node.example/data/hash1/2.jpg');
      expect(page.relationships.parentId, chapter.id);
    });

    test('links parse title/chapter in-app', () {
      expect(
        parseMangaDexLink('https://mangadex.org/title/manga-1/snow')?.kind,
        'manga',
      );
      expect(
        parseMangaDexLink('https://mangadex.org/chapter/chapter-1')?.kind,
        'chapter',
      );
      final Link? link = const MangaDexLinkParser().parse(
        'https://mangadex.org/title/manga-1',
      );
      expect(link?.type, LinkType.post);
      expect(link?.host, mangaDexHost);
    });

    test('rate limiter serializes with a gap', () async {
      final MangaDexRateLimiter limiter = MangaDexRateLimiter(
        minGap: const Duration(milliseconds: 60),
      );
      final Stopwatch watch = Stopwatch()..start();
      await Future.wait([
        limiter.run(() async => 1),
        limiter.run(() async => 2),
        limiter.run(() async => 3),
      ]);
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(110));
    });

    test('prohibited sexual-minor rule covers MangaDex', () {
      final Post post = mangaDexPostFromManga(
        _manga(rating: 'pornographic'),
        preferredLanguage: 'en',
      )!;
      final Post tagged = post.copyWith(
        tags: {
          ...post.tags,
          'general': [...?post.tags['general'], 'loli'],
        },
      );
      expect(postIsProhibited(host: mangaDexHost, post: tagged), isTrue);
      expect(postIsProhibited(host: mangaDexHost, post: post), isFalse);
    });
  });
}
