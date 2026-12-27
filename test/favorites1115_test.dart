import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1115 Favorites full width, responsive columns', () {
    final String stories =
        File('lib/studio/widget/stories.dart').readAsStringSync();
    // Favorites is this same page with initialMark, so the
    // §1113 full-width layout covers it (and Read/Watch
    // Later): no separate 600px column anywhere.
    expect(stories, contains("'favorites' => 'Favorites'"));
    expect(stories, contains('maxWidth: double.infinity'));
    expect('homeGridDelegate('.allMatches(stories).length, 4);
    expect(stories, isNot(contains('crossAxisCount: 2')));
  });
}
