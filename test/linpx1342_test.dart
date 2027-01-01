import 'dart:io';

import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1342: Okami PC capture — Linpx writing imported as the
// metadata-only placeholder, Read "" on Linpx. The HAR
// detail route is /pixiv/novel/<id>; §1218 fetched a
// /cache suffix present in no capture, which answered
// without title/content.
void main() {
  test('detail fetch tries the HAR route first', () {
    // §1375: /cache is only the 428/403 fallback now.
    final String src = File('lib/studio/data/fanfic.dart').readAsStringSync();
    expect(src, contains("'https://api.linpx.ink/pixiv/novel/\$id'"));
    expect(
      src.indexOf('pixiv/novel/\$id\''),
      lessThan(src.indexOf('pixiv/novel/\$id/cache')),
    );
  });

  test('single-newline content imports as paragraph blocks', () {
    final story = linpxStoryFromJson({
      'id': '29958514',
      'title': 'T',
      'userName': 'A',
      'tags': ['furry'],
      'content': 'Line one.\nLine two.\n\nLine three.',
    });
    expect(story.hasChapterText, isTrue);
    expect(story.chapters.single.blocks.length, 3);
    expect(story.chapters.single.words, greaterThan(0));
  });

  test('empty served title never titles the chapter ""', () {
    final story = linpxStoryFromJson({
      'id': '7',
      'title': '',
      'tags': <String>[],
      'content': 'Text.',
    });
    expect(story.chapters.single.title, 'Linpx novel 7');
  });
}
