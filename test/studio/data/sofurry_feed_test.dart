import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// SoFurry follows feed (`/feed?tab=submissions`): personalized
/// by the signed-in account's follows, website cookie only.
/// Hot/popular is `/popular` and never this feed.
void main() {
  Map<String, dynamic> item(String id) => {
    'id': id,
    'title': 'Work $id',
    'type': 11,
    'rating': 20,
    'publishedAt': '2026-12-01T10:00:00Z',
    'thumbUrl': 'https://sofurryfiles.com/thumb/$id.webp',
    'author': {'handle': 'somewolf', 'username': 'Some Wolf'},
  };

  test('payload maps items with author link and nsfw mark', () {
    final items = soFurryFeedItemsFromPayload({
      'submissions': {
        'data': [item('aaa111'), item('aaa111')],
      },
    });
    expect(items, hasLength(1));
    expect(items.single.link, 'https://sofurry.com/s/aaa111');
    expect(items.single.summary, 'by somewolf');
    expect(items.single.content, contains('https://sofurry.com/u/somewolf'));
    expect(items.single.nsfw, isTrue);
    expect(items.single.feedUrl, soFurryFeedUrl);
  });

  test('served relative and named dates become published', () {
    final DateTime now = DateTime(2026, 12, 9, 21, 30);
    expect(
      parseServedDate('3 hours ago', now: now),
      DateTime(2026, 12, 9, 18, 30),
    );
    expect(
      parseServedDate('an hour ago', now: now),
      DateTime(2026, 12, 9, 20, 30),
    );
    expect(
      parseServedDate('Today at 3:04 PM', now: now),
      DateTime(2026, 12, 9, 15, 4),
    );
    expect(parseServedDate('Wednesday', now: now), DateTime(2026, 12, 2));
    expect(
      parseServedDate('Dec 1 at 10:00 AM', now: now),
      DateTime(2026, 12, 1, 10),
    );
    final items = soFurryFeedItemsFromPayload({
      'submissions': {
        'data': [
          {...item('rel1'), 'publishedAt': '2 days ago'},
          {...item('epoch1'), 'publishedAt': '1764583200'},
          {
            ...item('nested1'),
            'publishedAt': {'iso': '2026-12-01T10:00:00Z'},
          },
          {...item('undated1'), 'publishedAt': null},
        ],
      },
    });
    expect(items[0].published, isNotNull);
    expect(items[1].published!.toUtc(), DateTime.utc(2025, 12, 1, 10));
    expect(items[2].published!.toUtc(), DateTime.utc(2026, 12, 1, 10));
    expect(items[3].published, isNull);
    expect(items[3].discoveredAt, isNotNull);
  });

  test('video feed item keeps kind and image thumbnail', () {
    final items = soFurryFeedItemsFromPayload({
      'submissions': {
        'data': [
          {
            ...item('clip1'),
            'type': 'video',
            'content': [
              {'displayUrl': 'https://sofurryfiles.com/clip1.mp4'},
            ],
          },
        ],
      },
    });
    expect(items.single.kind, FeedItemKind.video);
    expect(items.single.imageUrl, contains('thumb/clip1.webp'));
  });

  test('missing website session is an actionable error', () async {
    await expectLater(
      fetchSoFurryFeed(cookie: null),
      throwsA(
        isA<SoFurryException>().having(
          (e) => e.message,
          'message',
          contains('website session'),
        ),
      ),
    );
  });

  test('fetch pages /feed.data tab=submissions, deduped', () async {
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()..httpClientAdapter = _Adapter(requests, item);
    final items = await fetchSoFurryFeed(cookie: 'session=1', dio: dio);
    expect(items.map((e) => e.link), [
      'https://sofurry.com/s/aaa111',
      'https://sofurry.com/s/bbb222',
    ]);
    expect(requests.first.uri.path, '/feed.data');
    expect(requests.first.uri.queryParameters['tab'], 'submissions');
    expect(
      requests.first.uri.queryParameters['_routes'],
      'features/feed/routes/feed',
    );
    expect(requests.first.uri.queryParameters.containsKey('page'), isFalse);
    expect(requests.first.uri.queryParameters.containsKey('per_page'), isFalse);
    expect(requests.last.uri.queryParameters['page'], '2');
    expect(requests.first.headers['cookie'], 'session=1');
    expect(requests.first.headers['authorization'], isNull);
  });

  test('category payload prefers submissions over followingPreview', () {
    final items = soFurryFeedItemsFromPayload({
      'features/feed/routes/feed': {
        'data': {
          'tab': 'submissions',
          'category': 'writing',
          'followingPreview': [item('preview1'), item('preview2')],
          'submissions': {
            'data': [item('writing1')],
            'total': 1,
            'perPage': 100,
            'currentPage': 1,
            'lastPage': 1,
          },
        },
      },
    }, variant: soFurryFeedVariants.firstWhere((v) => v.id == 'writing'));
    // followingPreview in the real payload is a bare list;
    // either shape must not replace the filtered list.
    expect(items.map((e) => e.link), ['https://sofurry.com/s/writing1']);
  });

  test('all/activity payload maps statuses, not followingPreview', () {
    final items = soFurryFeedItemsFromPayload({
      'data': [
        {
          'id': 'status1',
          'type': 'submission_post',
          'text': 'New work',
          'adult': true,
          'createdAt': '2026-12-10T10:00:00Z',
          'user': {'handle': 'somewolf', 'username': 'Some Wolf'},
          'linkedSubmission': {
            'id': 'act111',
            'title': 'Activity work',
            'thumbnailUrl': 'https://sofurryfiles.com/thumb/act111.webp',
            'category': 'Artwork',
          },
        },
      ],
      'page': 1,
      'hasNextPage': true,
    }, variant: soFurryFeedVariants.firstWhere((v) => v.id == 'all'));
    expect(items, hasLength(1));
    expect(items.single.link, 'https://sofurry.com/s/act111');
    expect(items.single.title, 'Activity work');
    expect(items.single.summary, 'by somewolf');
    expect(items.single.nsfw, isTrue);
    expect(items.single.feedUrl, 'sofurry://feed/all');
  });

  test('fetch all/activity pages /api/feed, deduped', () async {
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()..httpClientAdapter = _ActivityAdapter(requests);
    final items = await fetchSoFurryFeed(
      cookie: 'session=1',
      variant: soFurryFeedVariants.firstWhere((v) => v.id == 'all'),
      dio: dio,
    );
    expect(items.map((e) => e.link), [
      'https://sofurry.com/s/act111',
      'https://sofurry.com/s/act222',
    ]);
    expect(requests.map((r) => r.uri.path), ['/api/feed', '/api/feed']);
    expect(requests.map((r) => r.uri.queryParameters['page']), ['1', '2']);
    expect(requests.first.headers['cookie'], 'session=1');
    expect(requests.first.headers['authorization'], isNull);
  });
  test('all requested feed variants are distinct options', () {
    expect(soFurryFeedVariants, hasLength(10));
    expect(soFurryFeedVariants.map((v) => v.url).toSet(), hasLength(10));
    expect(
      soFurryFeedVariants.map((v) => v.siteUrl),
      containsAll([
        'https://sofurry.com/feed?tab=submissions',
        'https://sofurry.com/feed',
        'https://sofurry.com/feed?tab=submissions&sort=popular',
        'https://sofurry.com/feed?tab=submissions&category=artwork',
        'https://sofurry.com/feed?tab=submissions&category=photography',
        'https://sofurry.com/feed?tab=submissions&category=writing',
        'https://sofurry.com/feed?tab=submissions&category=music',
        'https://sofurry.com/feed?tab=submissions&category=video',
        'https://sofurry.com/feed?tab=submissions&category=threedee',
        'https://sofurry.com/feed?tab=submissions&category=games',
      ]),
    );
    expect(
      soFurryFeedVariantForUrl('sofurry://feed/writing')?.title,
      'SoFurry feed — Writing',
    );
  });
}

class _ActivityAdapter implements HttpClientAdapter {
  _ActivityAdapter(this.requests);

  final List<RequestOptions> requests;

  Map<String, dynamic> status(String id) => {
    'id': 'status-$id',
    'type': 'submission_post',
    'text': 'Work $id',
    'adult': false,
    'createdAt': '2026-12-10T10:00:00Z',
    'user': {'handle': 'somewolf'},
    'linkedSubmission': {
      'id': id,
      'title': 'Work $id',
      'thumbnailUrl': 'https://sofurryfiles.com/thumb/$id.webp',
      'category': 'Artwork',
    },
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String page = options.uri.queryParameters['page'] ?? '1';
    final body = page == '1'
        ? {
            'data': [status('act111')],
            'page': 1,
            'hasNextPage': true,
          }
        : {
            'data': [status('act111'), status('act222')],
            'page': 2,
            'hasNextPage': false,
          };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.requests, this.item);

  final List<RequestOptions> requests;
  final Map<String, dynamic> Function(String id) item;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String page = options.uri.queryParameters['page'] ?? '1';
    final body = page == '1'
        ? {
            'submissions': {
              'data': [item('aaa111')],
              'hasNextPage': true,
            },
          }
        : {
            'submissions': {
              'data': [item('aaa111'), item('bbb222')],
              'hasNextPage': false,
            },
          };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
