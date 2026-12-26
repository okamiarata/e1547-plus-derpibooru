import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1034 detail with string numerics parses and caches for pool', () {
    final detail = parseNhentaiDetail({
      'id': '708987',
      'title': {'english': 'Wolf Tales [English]'},
      'cover': {
        'path': 'galleries/9/cover.webp',
        'width': '350',
        'height': '490',
      },
      'upload_date': '1700000000',
      'num_favorites': '1274',
      'tags': [
        {'type': 'tag', 'name': 'furry'},
      ],
      'pages': [
        {
          'number': '1',
          'path': 'galleries/9/1.webp',
          'thumbnail': 'galleries/9/1t.webp',
          'width': '1200',
          'height': '1700',
        },
        {'number': '2', 'path': 'galleries/9/2.webp'},
      ],
    });
    expect(detail.post.id, 708987);
    expect(detail.pages, hasLength(2));
    expect(detail.pages.first.width, 1200);
    // Pool reuses this read instead of refetching (§1034).
    expect(nhentaiCachedDetail(708987)?.pages, hasLength(2));
  });

  test('§1034 prohibited gallery never caches, string tag ids blocked', () {
    final detail = parseNhentaiDetail({
      'id': 708988,
      'title': {'english': 'Blocked'},
      'tags': [
        {'type': 'tag', 'name': 'lolicon'},
      ],
      'pages': [
        {'number': 1, 'path': 'galleries/10/1.webp'},
      ],
    });
    expect(detail.pages, hasLength(1));
    expect(nhentaiCachedDetail(708988), isNull);
    final List<Post> posts = parseNhentaiList({
      'result': [
        {
          'id': '708989',
          'english_title': 'Blocked by string tag id',
          'thumbnail': 'galleries/11/thumb.webp',
          'tag_ids': ['19440'],
        },
        {
          'id': '708990',
          'english_title': 'Safe Tales [English]',
          'thumbnail': 'galleries/12/thumb.webp',
          'tag_ids': ['7546'],
        },
      ],
    });
    expect(posts.map((Post p) => p.id), [708990]);
  });

  test('§1034 pool preferCache + transient retry wired', () {
    final String pool = File('lib/pool/data/client.dart').readAsStringSync();
    final String adapter = File(
      'lib/post/data/nhentai.dart',
    ).readAsStringSync();
    expect(pool, contains('preferCache: true'));
    expect(adapter, contains('outcome=pool-cache'));
    expect(adapter, contains('outcome=retry'));
    expect(adapter, contains('retryTransient: true'));
  });
}
