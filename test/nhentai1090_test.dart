import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1090 detail with pages but no tags is loaded, not partial', () {
    final detail = parseNhentaiDetail({
      'id': 675300,
      'title': {'english': 'No Tags'},
      'tags': <dynamic>[],
      'pages': [
        {'number': 1, 'path': 'galleries/3/1.webp'},
      ],
    });
    expect(detail.pages, hasLength(1));
    expect(isNhentaiPartialPost(detail.post), isFalse);
    // A re-parsed list card for the same id stays
    // partial and never overwrites the known detail.
    parseNhentaiList({
      'result': [
        {'id': 675300, 'english_title': 'No Tags', 'tag_ids': []},
      ],
    });
    expect(nhentaiKnownPost(675300), same(detail.post));
  });

  test('§1090 detail with no tags and no pages is loaded', () {
    final detail = parseNhentaiDetail({
      'id': 675301,
      'title': {'english': 'Empty Detail'},
      'tags': <dynamic>[],
      'pages': <dynamic>[],
    });
    expect(isNhentaiPartialPost(detail.post), isFalse);
  });

  test('§1090 list card is still partial', () {
    final posts = parseNhentaiList({
      'result': [
        {'id': 675302, 'english_title': 'Card', 'tag_ids': []},
      ],
    });
    expect(isNhentaiPartialPost(posts.single), isTrue);
  });

  test('§1090 skeleton ends when the detail query finishes', () {
    final String loading = File(
      'lib/post/widget/detail/loading.dart',
    ).readAsStringSync();
    expect(loading, contains('partialLoading'));
    expect(
      loading,
      contains('partial && (state.isLoading || state.isInitial)'),
    );
  });
}
