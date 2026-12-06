import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'journal block spans, table links, image metadata and video round-trip',
    () {
      final List<JournalBlock> blocks = [
        JournalBlock.text(
          'See wolf',
          spans: const [
            JournalTextSpan(text: 'See '),
            JournalTextSpan(
              text: 'wolf',
              url: 'https://e621.net/wiki_pages/wolf',
            ),
          ],
        ),
        JournalBlock.table(
          const [
            ['Name'],
            ['Wolf'],
          ],
          cellSpans: const [
            [
              [JournalTextSpan(text: 'Name')],
            ],
            [
              [
                JournalTextSpan(
                  text: 'Wolf',
                  url: 'https://e621.net/wiki_pages/wolf',
                ),
              ],
            ],
          ],
        ),
        JournalBlock.image(
          kind: 'url',
          value: 'https://static.wikia.nocookie.net/x.png',
          caption: 'Twilight',
          captionSpans: const [
            JournalTextSpan(text: 'Twilight', url: 'https://example.com'),
          ],
          width: 320,
          height: 200,
          referer: 'https://mlp.fandom.com/wiki/Twilight_Sparkle',
        ),
        JournalBlock.video(
          url: 'https://example.com/clip.mp4',
          poster: 'https://example.com/poster.jpg',
          caption: 'Clip',
        ),
      ];
      final List<JournalBlock> decoded = journalBlocksFromJson(
        journalBlocksToJson(blocks),
      );
      expect(decoded, blocks);
      expect(decoded[0].textSpans.last.url, 'https://e621.net/wiki_pages/wolf');
      expect(decoded[1].tableCellSpans[1][0].single.text, 'Wolf');
      expect(decoded[2].imageWidth, 320);
      expect(decoded[3].videoUrl, 'https://example.com/clip.mp4');
    },
  );

  test('media headers send Referer for Fandom and Pixiv only', () {
    expect(
      mediaHttpHeaders(
        'https://static.wikia.nocookie.net/mlp/images/x.png',
        referer: 'https://mlp.fandom.com/wiki/Twilight_Sparkle',
      ),
      {'Referer': 'https://mlp.fandom.com/wiki/Twilight_Sparkle'},
    );
    expect(mediaHttpHeaders('https://i.pximg.net/img/x.jpg'), {
      'Referer': 'https://www.pixiv.net/',
    });
    expect(mediaHttpHeaders('https://example.com/x.jpg'), isNull);
  });

  test('FeedItem copyWith can clear nullable image', () {
    const FeedItem item = FeedItem(
      title: 'A',
      link: 'https://example.com/a',
      imageUrl: 'https://example.com/cover.jpg',
      feedTitle: 'Feed',
      feedUrl: 'https://example.com/feed',
    );
    expect(item.copyWith(imageUrl: null).imageUrl, isNull);
    expect(item.copyWith().imageUrl, item.imageUrl);
  });

  test('built-in wiki sources include Gallery wikis once', () {
    final List<String> ids = builtInWikiSites.map((site) => site.id).toList();
    expect(ids.toSet().length, ids.length);
    expect(
      ids,
      containsAll(['e621-wiki', 'derpibooru-tags', 'urban-dictionary']),
    );
    expect(ids.where((id) => id.contains('e926')), isEmpty);
    expect(ids.where((id) => id.contains('blep')), isEmpty);
    expect(ids.where((id) => id == 'mlp-fandom').length, 1);
  });

  test('journal hero candidates include grid, link, post and large images', () {
    final List<NoteImage> candidates = journalHeroCandidates(
      [NoteImage.url('https://example.com/attached.jpg')],
      [
        JournalBlock.image(kind: 'url', value: 'https://example.com/large.jpg'),
        JournalBlock.grid([
          JournalBlock.image(
            kind: 'url',
            value: 'https://example.com/grid.jpg',
          ),
        ]),
        JournalBlock.link(url: 'https://example.com/linked.png'),
        JournalBlock.post('https://e621.net/posts/123'),
        JournalBlock.link(url: 'https://example.com/page'),
      ],
    );
    expect(candidates.map((image) => image.value), [
      'https://example.com/attached.jpg',
      'https://example.com/large.jpg',
      'https://example.com/grid.jpg',
      'https://example.com/linked.png',
      'https://e621.net/posts/123',
    ]);
  });

  test('lore import from article uses redirect destination', () {
    final LoreEntry entry = loreEntryFromWikiArticle(
      WikiArticle(
        title: 'Club Fur',
        wikiName: 'WikiFur (English)',
        articleUrl: 'https://en.wikifur.com/wiki/Club_Fur',
        blocks: [JournalBlock.text('Destination body')],
      ),
    );
    expect(entry.title, 'Club Fur');
    expect(entry.sourceUrl, 'https://en.wikifur.com/wiki/Club_Fur');
    expect(entry.blocks.single.text, 'Destination body');
  });

  test('Urban Dictionary define parses cross-links and pagination', () async {
    Uri? requested;
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requested = options.uri;
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              statusCode: 200,
              data: {
                'list': [
                  {
                    'word': 'yeet',
                    'definition': 'To throw [something] hard.',
                    'example': 'He yeeted the [ball].',
                    'author': 'someone',
                    'permalink':
                        'https://www.urbandictionary.com/define.php?term=yeet&defid=1',
                    'written_on': '2020-01-01T00:00:00.000Z',
                    'defid': 1,
                    'thumbs_up': 0,
                    'thumbs_down': 0,
                    'image_urls': <String>[],
                    'sound_urls': <String>[],
                  },
                ],
              },
            ),
          );
        },
      ),
    );
    final WikiArticle? article = await UrbanDictionaryClient(
      dio: dio,
    ).fetchArticle('yeet', page: 2);
    expect(requested?.queryParameters['term'], 'yeet');
    expect(requested?.queryParameters['page'], '2');
    expect(article, isNotNull);
    expect(article!.sourceKind, 'urban-dictionary');
    expect(
      article.blocks
          .expand((block) => block.textSpans)
          .where((span) => span.url != null)
          .map((span) => span.url),
      contains('https://www.urbandictionary.com/define.php?term=something'),
    );
  });

  test('Flayrah full article extraction keeps body and drops chrome', () {
    final String? body = extractArticleBodyHtml(
      '<html><body><nav>Menu</nav><article><div class="field--name-body"> '
      '<p>${'Full article paragraph. ' * 20}</p>'
      '<div class="share">Share</div></div></article></body></html>',
    );
    expect(body, contains('Full article paragraph.'));
    expect(body, isNot(contains('Menu')));
    expect(body, isNot(contains('Share')));
  });
}
