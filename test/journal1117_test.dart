import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1117 Journal/Notes two Card columns on PC, one on phone', () {
    final String notes =
        File('lib/studio/widget/notes.dart').readAsStringSync();
    final String feeds =
        File('lib/studio/widget/feeds.dart').readAsStringSync();
    // Shared §1116 helper: two alternating columns only
    // at wide width, one column below it.
    expect(feeds, contains('class FeedCardColumns'));
    expect(feeds, contains('constraints.maxWidth < 900'));
    // Journal/Notes page at full content width (never
    // the 600px column) and its Cards through the helper.
    expect(notes, contains('§1117'));
    expect(notes, contains('maxWidth: double.infinity'));
    expect('FeedCardColumns('.allMatches(notes).length, 1);
    expect(notes, contains('JournalEntryCard('));
    expect(notes, contains('NoteCard('));
    // Detail/editor keep their reading width: only the
    // list page goes full width.
    expect('maxWidth: double.infinity'.allMatches(notes).length, 1);
  });
}
