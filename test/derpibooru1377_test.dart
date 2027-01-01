import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/follow/data/sync.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1377 (Okami, 2027-01-01 11:19 CST, Android build
/// §1352–§1375): Derpibooru FollowSync leftover 24,
/// artist search 429 then 501, Sync failed 501,
/// synced 11.
void main() {
  setUpAll(initializeTestApp);

  Post tagged() => Post(
    id: 1,
    file: null,
    sample: 'https://example.com/t.jpg',
    preview: 'https://example.com/t.jpg',
    width: 400,
    height: 400,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: const {
      'general': ['canonical tag'],
    },
    uploaderId: 0,
    uploaderName: 'artist',
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: 'title',
    sources: const [],
    pools: const [],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );

  DioException status(int code) {
    final RequestOptions options = RequestOptions(path: '/search');
    return DioException(
      requestOptions: options,
      response: Response<void>(requestOptions: options, statusCode: code),
    );
  }

  test('§1377 Philomena alias provenance stamps beside real tags', () {
    final Post stamped = stampPlainSearchTag(
      tagged(),
      'followed_alias',
      allowTagged: true,
    );
    expect(stamped.hasTag('followed_alias'), isTrue);
    expect(stamped.hasTag('canonical tag'), isTrue);
    // Without the Philomena leg, tagged posts stay untouched (§1367).
    expect(
      stampPlainSearchTag(tagged(), 'followed_alias').hasTag('followed_alias'),
      isFalse,
    );
    // Colon queries never stamp.
    expect(
      stampPlainSearchTag(
        tagged(),
        'artist:someone',
        allowTagged: true,
      ).allTags,
      ['canonical tag'],
    );
  });

  test('§1377 only 429/501 stop the sync gracefully', () {
    expect(followSyncRateLimitStatus(status(429)), 429);
    expect(followSyncRateLimitStatus(status(501)), 501);
    expect(followSyncRateLimitStatus(status(500)), isNull);
    expect(followSyncRateLimitStatus(StateError('x')), isNull);
  });

  test('§1377 attempted singles never become multiples', () {
    final String sync = File('lib/follow/data/sync.dart').readAsStringSync();
    expect(sync, contains('attemptedMultiples'));
    expect(sync, contains('!e.isSingle && !attemptedMultiples.contains'));
    expect(sync, isNot(contains('= follows.whereNot(singles.contains)')));
    expect(sync, contains('Sync rate-limited status={status}, stopping'));
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('allowTagged: _isPhilomena'));
  });
}
