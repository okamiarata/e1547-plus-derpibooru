import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1113 Stories/Fanfics full width, responsive columns', () {
    final String stories =
        File('lib/studio/widget/stories.dart').readAsStringSync();
    // §1113: the Stories list page fills the content width
    // like Fiction Home (§1112), never the 600px column.
    expect(stories, contains('maxWidth: double.infinity'));
    // All four grids (characters/comics/lore/stories in
    // Favorites/Read/Watch Later + stories) use the shared
    // responsive delegate; no fixed 2 columns remain.
    expect('homeGridDelegate('.allMatches(stories).length, 4);
    expect(stories, isNot(contains('crossAxisCount: 2')));
  });
}
