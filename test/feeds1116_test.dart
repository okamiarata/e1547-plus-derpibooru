import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1116 Feeds Cards two columns on PC, one on phone', () {
    final String feeds =
        File('lib/studio/widget/feeds.dart').readAsStringSync();
    final String saved =
        File('lib/studio/widget/feed_saved.dart').readAsStringSync();
    final String search =
        File('lib/studio/widget/feeds_search.dart').readAsStringSync();
    // Shared helper: two alternating Card columns only
    // at wide width, one column below it.
    expect(feeds, contains('class FeedCardColumns'));
    expect(feeds, contains('constraints.maxWidth < 900'));
    expect(feeds, contains('for (int i = 0; i < cards.length; i += 2)'));
    expect(feeds, contains('for (int i = 1; i < cards.length; i += 2)'));
    // Stream + Saved view use it, at full content width
    // (never the 600px column that forced one column).
    expect('FeedCardColumns('.allMatches(feeds).length, 3);
    expect(feeds, contains('maxWidth: double.infinity'));
    // Saved sections (Favorites/History/Saved/Watch
    // Later) and Feeds search match the stream.
    expect(saved, contains('FeedCardColumns('));
    expect(saved, contains('maxWidth: double.infinity'));
    expect('FeedCardColumns('.allMatches(search).length, 3);
    expect(search, contains('maxWidth: double.infinity'));
  });
}
