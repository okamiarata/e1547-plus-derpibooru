import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1413: import no cover/tags, fallback title (PC).
void main() {
  test('dom meta fills cover tags title author', () {
    final cache = linpxStoryFromJson(
      {'content': 'One.\nTwo.'},
      fallbackId: '26977549',
    );
    expect(cache.title, 'Linpx novel 26977549');
    expect(cache.coverUrl, isNull);
    expect(cache.tags, isEmpty);
    final story = linpxStoryWithDomMeta(cache, {
      'title': 'Zootopia: Matchmaking Days, Boundless Future',
      'author': 'A',
      'authorUrl': 'https://linpx.ink/pixiv/user/1',
      'cover': 'https://i.pximg.net/c/600x600/x.jpg',
      'tags': ['Nick', 'Judy', 'WildeHopps', 'disney'],
    });
    expect(story.title, contains('Zootopia'));
    expect(story.chapters.single.title, story.title);
    expect(story.coverUrl, startsWith('https://pximg.linpx.ink/?url='));
    expect(story.tags, ['nick', 'judy', 'wildehopps', 'disney']);
    expect(story.author, 'A');
  });

  test('served metadata wins, script extracts meta', () {
    final served = linpxStoryFromJson({
      'id': '7',
      'title': 'Real',
      'tags': ['furry'],
      'content': 'One.',
      'coverUrl': 'https://i.pximg.net/y.jpg',
    });
    final story = linpxStoryWithDomMeta(served, {
      'title': 'Other',
      'cover': 'https://i.pximg.net/z.jpg',
      'tags': ['extra'],
    });
    expect(story.title, 'Real');
    expect(story.coverUrl, contains('y.jpg'));
    expect(story.tags, ['furry', 'extra']);
    final script = linpxHiddenDetailScript('7');
    expect(script, contains('og:image'));
    expect(script, contains('meta: meta()'));
  });
}
