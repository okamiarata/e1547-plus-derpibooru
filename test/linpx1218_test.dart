import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1218 fixtures mirror the live guest API verified
// 2026-12-30 (recent/search/detail cache payloads).
void main() {
  test('parse Linpx links', () {
    expect(
      parseLinpxNovelId('https://linpx.ink/pixiv/novel/30028902'),
      '30028902',
    );
    expect(parseLinpxNovelId('https://linpx.ink/pn/123'), '123');
    expect(parseLinpxNovelId('https://example.com/pixiv/novel/123'), isNull);
  });

  test('search result keeps tags, R-18 marked', () {
    final r = linpxSearchResultFromJson({
      'id': '1',
      'title': 'T',
      'userName': 'A',
      'tags': ['R-18', 'furry', '兽人'],
      'length': 100,
    });
    expect(r, isNotNull);
    expect(r!.nsfw, isTrue);
    expect(r.tags, contains('兽人'));
    expect(r.source, linpxSource);
  });

  test('hard block: Chinese minor tags + R-18 never surface', () {
    for (final tag in ['兽太', '正太', '萝莉', '小男孩', '兽人/兽太']) {
      expect(
        linpxSearchResultFromJson({
          'id': '2',
          'title': 'T',
          'tags': ['R-18', tag],
        }),
        isNull,
        reason: tag,
      );
      expect(
        () => linpxStoryFromJson({
          'id': '2',
          'title': 'T',
          'tags': ['R-18', tag],
          'content': 'x',
        }),
        throwsA(isA<FanficException>()),
        reason: tag,
      );
    }
    // Safe work with a minor-signal tag and no sexual
    // context stays (same rule as other fanfic sources).
    expect(
      linpxSearchResultFromJson({
        'id': '3',
        'title': 'T',
        'tags': ['少年', '日常'],
      }),
      isNotNull,
    );
  });

  test('detail imports full guest chapter text', () {
    final story = linpxStoryFromJson({
      'id': '30028902',
      'title': 'T',
      'userName': 'A',
      'userId': '9',
      'tags': ['R-18', 'furry'],
      'desc': 'D',
      'length': 10,
      'content': 'Para one.\n\nPara two.',
      'series': {'id': '5', 'title': 'Series'},
    });
    expect(story.source, linpxSource);
    expect(story.nsfw, isTrue);
    expect(story.chapters.single.hasText, isTrue);
    expect(story.chapters.single.blocks.length, 2);
  });
}
