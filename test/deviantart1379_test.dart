import 'package:e1547/post/data/deviantart.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/deviantart_feed.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1379 (Okami, 2027-01-01 11:27 CST, Android build
/// §1352–§1375): browse 404 on first page is expected
/// (§1369), but the UTF-16 TextSpan error persisted —
/// §1369 only cleaned DA title/excerpt; author, tags,
/// metadata description, feed items and cached posts
/// still carried lone surrogates.
void main() {
  setUpAll(initializeTestApp);

  test('§1379 shared helper + ellipse never splits a pair', () {
    expect(wellFormedUtf16('a\uD83D b'), 'a\uFFFD b');
    expect(wellFormedUtf16('ok \u{1F600}'), 'ok \u{1F600}');
    expect('ab\u{1F600}cd'.ellipse(3), 'ab\u{1F600}...');
    expect('a\uD83D'.ellipse(9), 'a\uFFFD');
  });

  test('§1379 API deviation author/tags cleaned', () {
    final post = deviantArtPostFromApiDeviation({
      'url': 'https://www.deviantart.com/x/art/Y-123',
      'title': 't\uD83D',
      'excerpt': 'e\uDE00',
      'author': {'username': 'au\uD83Dthor'},
      'content': {'src': 'https://x/y.jpg', 'width': 10, 'height': 10},
    });
    expect(post, isNotNull);
    expect(post!.description, 'e\uFFFD');
    expect(post.uploaderName, 'au\uFFFDthor');
    final merged = deviantArtPostWithMetadata(post, {
      'description': 'd\uD83D',
      'tags': [
        {'tag_name': 'ta\uDE00g'},
      ],
    });
    expect(merged.description, 'd\uFFFD');
    expect(merged.allTags, contains('ta\uFFFDg'));
  });

  test('§1379 cached Post.fromJson cleaned on read', () {
    final post = Post.fromJson({
      'id': 1,
      'file': null,
      'sample': null,
      'preview': null,
      'width': 1,
      'height': 1,
      'ext': 'jpg',
      'size': 0,
      'variants': null,
      'tags': {
        'general': ['x\uD83D'],
      },
      'uploader_id': 0,
      'uploader_name': 'u\uDE00',
      'created_at': '2027-01-01T00:00:00.000Z',
      'updated_at': null,
      'score': 0,
      'vote': null,
      'is_deleted': false,
      'rating': 's',
      'fav_count': 0,
      'is_favorited': false,
      'comment_count': 0,
      'description': 'desc\uD83D',
      'sources': <String>[],
      'pools': null,
      'relationships': {
        'parent_id': null,
        'has_children': false,
        'has_active_children': null,
        'children': <int>[],
      },
    });
    expect(post.description, 'desc\uFFFD');
    expect(post.uploaderName, 'u\uFFFD');
    expect(post.allTags, ['x\uFFFD']);
  });

  test('§1379 feed item title/summary cleaned', () {
    final item = deviantArtEntryFeedItem({
      'url': 'https://www.deviantart.com/x/journal/Y-1',
      'title': 'ti\uD83Dtle',
      'excerpt': 'ex\uDE00cerpt',
      'author': {'username': 'au\uD83D'},
    });
    expect(item, isNotNull);
    expect(item!.title, 'ti\uFFFDtle');
    expect(item.summary, contains('au\uFFFD'));
    expect(item.summary, contains('ex\uFFFDcerpt'));
  });
}
