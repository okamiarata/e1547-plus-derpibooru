import 'dart:io';

import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1383: detail 428, cache ok text=absent repeated.
void main() {
  test('cache absent goes hidden, token never embedded/posted', () {
    final String src = File('lib/studio/data/fanfic.dart').readAsStringSync();
    expect(src, contains('variant=hidden-api'));
    expect(src, contains('variant=hidden-dom'));
    expect(src, contains('cacheStory = story'));
    final String script = linpxHiddenDetailScript('7');
    expect(script, contains('x-linpx-token'));
    expect(script, contains('localStorage'));
    // Token stays in page: envelope never carries it.
    expect(script, isNot(contains('token:')));
    expect(script, contains("kind: 'dom'"));
  });

  test('content variants and DOM merge give chapter text', () {
    final story = linpxStoryFromJson({
      'id': '7',
      'title': 'T',
      'userName': 'A',
      'tags': ['furry'],
      'novelText': 'One.\nTwo.',
    });
    expect(story.hasChapterText, isTrue);
    final cache = linpxStoryFromJson({
      'id': '7',
      'title': 'T',
      'userName': 'A',
      'tags': ['furry'],
    });
    expect(cache.hasChapterText, isFalse);
    final merged = linpxStoryWithReaderText(cache, 'Para one.\nPara two.');
    expect(merged.hasChapterText, isTrue);
    expect(merged.chapters.single.blocks.length, 2);
    expect(merged.contentNote, isNull);
  });
}
