import 'dart:io';

import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1375: Okami Android search ok, detail 428 — the HAR
// detail request carries X-Linpx-Version; the app sent
// only Referer. No captured token is ever embedded.
void main() {
  test('detail sends version precondition, cache fallback on 428', () {
    final String src = File('lib/studio/data/fanfic.dart').readAsStringSync();
    expect(src, contains("'X-Linpx-Version': '1.0'"));
    expect(src, contains('status == 428'));
    expect(src, contains('pixiv/novel/\$id/cache'));
    // §1383: token header only inside hidden page script
    // (site-minted, never embedded, never in Dio headers).
    expect(src, isNot(contains("'X-Linpx-Token'")));
  });

  test('wrapped cache payload unwraps to chapter text', () {
    final story = linpxStoryFromJson({
      'novel': {
        'id': '7',
        'title': 'T',
        'userName': 'A',
        'tags': ['furry'],
        'content': 'Line one.\nLine two.',
      },
    });
    expect(story.title, 'T');
    expect(story.hasChapterText, isTrue);
    expect(story.chapters.single.blocks.length, 2);
  });
}
