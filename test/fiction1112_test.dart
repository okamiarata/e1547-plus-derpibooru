import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1112 Fiction/Creator Home full width, responsive columns', () {
    final String fiction =
        File('lib/studio/widget/characters_home.dart').readAsStringSync();
    final String creator =
        File('lib/studio/widget/creator_home.dart').readAsStringSync();
    expect(fiction, contains('maxWidth: double.infinity'));
    expect(creator, contains('maxWidth: double.infinity'));
    expect(fiction, isNot(contains('crossAxisCount: 2')));
    expect(fiction, contains('tileCrossAxisCount(maxWidth'));
    expect(fiction, contains('chosenGridColumns(context, settings)'));
    // Comics section uses the same responsive grid.
    expect(fiction, contains('_ComicHomeTile(comic: comic)'));
  });
}
