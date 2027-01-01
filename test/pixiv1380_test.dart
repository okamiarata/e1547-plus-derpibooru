import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

// §1380 (Okami 2027-01-01 11:30 CST, Android Pixiv R18
// build §1352–§1375): FollowSync leftover 5, PixivLike
// csrf challenge-page (home), hidden failed-timeout
// attempt=0 seeded=1 storage=0.
void main() {
  setUpAll(initializeTestApp);

  test('§1380 Pixiv provenance stamps followed tag beside original', () {
    final Post post = Post(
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
        'general': ['original-tag'],
      },
      uploaderId: 0,
      uploaderName: 'artist',
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.e,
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
    final Post stamped = stampPlainSearchTag(
      post,
      'followed_tag',
      allowTagged: true,
    );
    expect(stamped.hasTag('followed_tag'), isTrue);
    expect(stamped.hasTag('original-tag'), isTrue);
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('allowTagged: _isPhilomena || _isPixiv'));
  });

  test('§1380 csrf walk and warm hidden retry', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    final String hidden = client.substring(
      client.indexOf('_pixivBookmarkHidden'),
      client.indexOf('Future<void> _pixivSetBookmarkDio'),
    );
    expect(hidden, contains('warmRetried'));
    expect(hidden, contains("outcome == 'failed-timeout'"));
    expect(hidden, contains("'ms': watch.elapsedMilliseconds"));
    final String csrf = client.substring(
      client.indexOf('_pixivCsrfToken'),
    );
    expect(csrf, contains('leg.leg != legs.last.leg'));
    expect(csrf, contains('leg.leg == legs.last.leg'));
  });
}
