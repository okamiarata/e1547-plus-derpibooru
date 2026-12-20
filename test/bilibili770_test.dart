import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §770 Bilibili Home «without cards» signed in.
void main() {
  test('§770 rcmd/popular JSON parses into cards', () {
    final entries = bilibiliEntriesFromApi({
      'code': 0,
      'data': {
        'item': [
          {
            'bvid': 'BV1xx411c7mD',
            'title': 'Video <em>uno</em>',
            'pic': '//i0.hdslb.com/a.jpg',
            'owner': {'name': 'autor'},
            'tname': '动画',
          },
          {'bvid': 'BV1xx411c7mD', 'title': 'dup'},
          {'title': 'sin bvid'},
        ],
      },
    });
    expect(entries, hasLength(1));
    expect(entries.single.url, 'https://www.bilibili.com/video/BV1xx411c7mD');
    expect(entries.single.thumbnailUrl, 'https://i0.hdslb.com/a.jpg');
    expect(entries.single.author, 'autor');
  });
}
