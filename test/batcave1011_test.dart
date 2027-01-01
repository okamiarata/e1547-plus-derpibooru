import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1011 preset Manga-only, mixed, guest+web session, no API key', () {
    const String host = 'https://batcave.biz';
    expect(sourcePresetForHost(host)?.name, 'BatCave');
    expect(isBatCaveHost(host), isTrue);
    expect(isMangaSeriesSource(host), isTrue);
    expect(isCommunityGallerySource(host), isFalse);
    // Mixed western catalogue: not NSFW-classified.
    expect(isNsfwClassifiedSourceHost(host), isFalse);
    expect(sourceGuestAllowed(host), isTrue);
    expect(sourceWebsiteSessionOnly(host), isTrue);
    expect(sourceOffersApiKeyField(host), isFalse);
    expect(isKnownNonBooruHost(host), isTrue);
  });

  test('§1011 list parser: HAR cards, chrome out, safe stays', () {
    final List<Post> posts = parseBatCaveList('''
      <a href="https://batcave.biz/38792-midnight-spider-man-2026.html">
        <img data-src="/uploads/mini/300x450/e3/abc.webp" src="data:image/gif;base64,x"
             alt="Midnight Spider-Man (2026-)">
      </a>
      <a href="https://batcave.biz/82-absolute-carnage.html">
        <img data-src="/uploads/posts/poster/62/x.jpg" alt="Absolute Carnage (2019)">
      </a>
      <a href="/character/202-wolverine/"><img src="/uploads/characters/w.jpg" alt="Wolverine"></a>
      <a href="/comix/page/2/">2</a>
      <a href="https://batcave.biz/38792-midnight-spider-man-2026.html">
        <img data-src="/uploads/mini/300x450/e3/abc.webp" alt="dup">
      </a>
    ''');
    expect(posts, hasLength(2));
    expect(posts.first.id, 38792);
    expect(posts.first.rating, Rating.s);
    expect(posts.first.preview, contains('/uploads/mini/'));
    expect(batCaveKeyForId(82), 'comic:82-absolute-carnage');
  });

  test('§1011 detail: chapters reading order, publisher/artist tags', () {
    final detail = parseBatCaveDetail(
      '''
      <h1>Absolute Carnage (2019)</h1>
      <meta property="og:image" content="https://batcave.biz/uploads/posts/hd/82.webp">
      <a href="https://batcave.biz/ComicList/y=2019/">2019</a>
      <a href="https://batcave.biz/ComicList/p=80/">Marvel Comics</a>
      <a href="https://batcave.biz/ComicList/w=Donny%20Cates/">Donny Cates</a>
      <a href="https://batcave.biz/ComicList/a=Ryan%20Stegman/">Ryan Stegman</a>
      <a href="/character/204-captain-america/">Captain America</a>
      <a href="/reader/82/596"><span></span>&nbsp; Start Reading</a>
      <a href="/reader/82/597">Absolute Carnage (2019) #5</a>
      <a href="/reader/82/601">Absolute Carnage (2019) #1</a>
      <a href="/reader/82/596">Absolute Carnage (2019) #Director's Cut 1</a>
    ''',
      82,
      'absolute-carnage',
    );
    expect(detail.post.allTags, contains('marvel_comics'));
    expect(detail.post.uploaderName, 'Ryan Stegman');
    expect(detail.chapters, hasLength(3));
    expect(detail.chapters.first.description, contains("Director's Cut"));
    expect(detail.chapters.last.description, contains('#5'));
    expect(detail.post.relationships.children, [
      for (final Post c in detail.chapters) c.id,
    ]);
  });

  test('§1011 reader __DATA__ pages + routes + mixed block', () {
    final reader = parseBatCaveReader(
      '''
      <script>window.__DATA__ = {"is_logged":false,
      "images":["https://img.batcave.biz/img/1/82/596/1-aaa.jpg?s=x",
                "https://img.batcave.biz/img/1/82/596/2-bbb.jpg?s=y"],
      "post_title":"Absolute Carnage (2019)"};</script>
    ''',
      newsId: 82,
      chapterId: 596,
    );
    expect(reader.pages, hasLength(2));
    expect(reader.pages.first.file, contains('img.batcave.biz'));
    expect(reader.pages.first.description, contains('página 1'));

    expect(batCaveListUrl('', 1), 'https://batcave.biz/comix/page/1/'); // §1338
    expect(batCaveListUrl('', 3), 'https://batcave.biz/comix/page/3/');
    expect(batCaveListUrl('order:score', 1), 'https://batcave.biz/watched/');
    expect(batCaveListUrl('order:score', 2), isNull);
    expect(
      batCaveListUrl('character:202-wolverine', 1),
      'https://batcave.biz/character/202-wolverine/',
    );
    expect(
      batCaveListUrl('publisher:80', 1),
      'https://batcave.biz/ComicList/p=80/',
    );
    expect(batCaveListUrl('spider man', 1), isNull); // quicksearch form

    // Mixed block: minor + sexual blocked, safe teen stays.
    expect(
      prohibitedSignals(
        host: batCaveBaseUrl,
        tags: ['teen', 'hentai'],
        rating: Rating.q,
      ),
      isTrue,
    );
    expect(
      prohibitedSignals(
        host: batCaveBaseUrl,
        tags: ['teen_titans'],
        rating: Rating.s,
      ),
      isFalse,
    );
    expect(batCaveRating(['hentai']), Rating.e);
    expect(batCaveRating(['superhero']), Rating.s);
  });

  test('§1011 characters parser for Categories', () {
    final characters = parseBatCaveCharacters('''
      <a href="/character/202-wolverine/"><img src="/uploads/characters/w.jpg" alt="Wolverine"></a>
      <a href="/characters/page/2/">2</a>
    ''');
    expect(characters, hasLength(1));
    expect(characters.single.name, 'Wolverine');
    expect(characters.single.query, 'character:202-wolverine');
  });
}
