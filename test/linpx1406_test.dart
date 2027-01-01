import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1406: import no cover, browse bare /pixiv/novel/.
void main() {
  test('missing id falls back to requested, cover proxied', () {
    final story = linpxStoryFromJson(
      {
        'title': 'T',
        'userName': 'A',
        'tags': ['furry'],
        'content': 'One.\nTwo.',
        'coverUrl': 'https://i.pximg.net/c/600x600/novel-cover-master/x.jpg',
      },
      fallbackId: '29958514',
    );
    expect(story.externalId, '29958514');
    expect(story.sourceUrl, 'https://linpx.ink/pixiv/novel/29958514');
    expect(story.chapters.single.link, story.sourceUrl);
    expect(story.coverUrl, startsWith('https://pximg.linpx.ink/?url='));
    expect(story.coverUrl, contains('&w=600'));
  });

  test('nested cover variant and search cover proxied', () {
    final story = linpxStoryFromJson({
      'novelId': 7,
      'title': 'T',
      'tags': ['furry'],
      'content': 'One.',
      'cover': {'url': '//i.pximg.net/x.jpg'},
    });
    expect(story.sourceUrl, 'https://linpx.ink/pixiv/novel/7');
    expect(story.coverUrl, startsWith('https://pximg.linpx.ink/?url='));
    final result = linpxSearchResultFromJson({
      'id': '7',
      'title': 'T',
      'tags': ['furry'],
      'coverUrl': 'https://i.pximg.net/x.jpg',
    })!;
    expect(result.url, 'https://linpx.ink/pixiv/novel/7');
    expect(result.coverUrl, startsWith('https://pximg.linpx.ink/?url='));
    expect(linpxCoverUrl({'coverUrl': ''}), isNull);
  });
}
