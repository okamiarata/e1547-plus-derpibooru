import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1000 list: only library works, chrome cards out', () {
    // Screenshot 2026-12-24 21:43 CST: scan groups,
    // a character and authors became cards.
    final List<Post> posts = parseTmoHentaiList('''
      <a href="/groups/12/hs-enfermos"><img src="https://x.test/g.jpg" alt="HS Enfermos"></a>
      <a href="/characters/34/earl-hickey"><img src="https://x.test/c.jpg" alt="Earl Hickey"></a>
      <a href="/authors/56/miyagi"><img src="https://x.test/a.jpg" alt="MiyagiComics"></a>
      <a href="/filter/vanilla"><img src="https://x.test/f.jpg" alt="Vanilla"></a>
      <a href="/library/comic/19093/wolf-tales" title="Wolf Tales">
        <img src="https://tmohentai.app/uploads/wolf.jpg" alt="Wolf Tales">
      </a>
      <a href="/library/doujinshi/19095/otra-obra">
        <img src="https://tmohentai.app/uploads/otra.jpg" alt="Otra Obra">
      </a>
      <a href="/library/comic/19093/wolf-tales"><img src="https://x.test/dup.jpg"></a>
      <a href="/library/comic/19096/obra-lolicon">
        <img src="https://x.test/b.jpg" alt="lolicon comic">
      </a>
    ''');
    expect(posts, hasLength(2));
    expect(posts.first.description, contains('Wolf Tales'));
    expect(
      tmoHentaiSlugForId(posts.first.id),
      'library/comic/19093/wolf-tales',
    );
    expect(posts.every((p) => p.rating == Rating.e), isTrue);
  });

  test('§1000 next page: site link only, never invented', () {
    expect(
      parseTmoHentaiNextPageUrl(
        '<a rel="next" href="/?page=2">Siguiente</a>',
        'https://tmohentai.app/',
      ),
      'https://tmohentai.app/?page=2',
    );
    expect(
      parseTmoHentaiNextPageUrl(
        '<nav class="pagination"><a href="/filter/vanilla/?page=3">3</a>'
            '<a href="/filter/vanilla/?page=2">2</a></nav>',
        'https://tmohentai.app/filter/vanilla/',
      ),
      'https://tmohentai.app/filter/vanilla/?page=2',
    );
    expect(
      parseTmoHentaiNextPageUrl(
        '<a href="/library/comic/1/x"><img src="https://x.test/x.jpg"></a>',
        'https://tmohentai.app/',
      ),
      isNull,
    );
    // No invented /page/N/ route any more.
    expect(tmoHentaiListUrl('', 2), 'https://tmohentai.app/');
  });

  test('§1000 detail: uploads linked, related covers not pages', () {
    final detail = parseTmoHentaiDetail('''
      <main><h1>Wolf Tales</h1>
      <meta property="og:image" content="https://tmohentai.app/uploads/cover.jpg">
      <a href="/filter/vanilla">Vanilla</a>
      <a href="/authors/56/mr-e">Mr E</a>
      <a href="/view_uploads/2019">Capítulo 1</a>
      <a href="/view_uploads/2020">Capítulo 2</a>
      <a href="/library/comic/999/relacionada">
        <img src="https://tmohentai.app/uploads/related.jpg">
      </a>
      </main>
    ''', 'library/comic/19093/wolf-tales');
    expect(detail.uploads, ['2019', '2020']);
    expect(detail.post.preview, contains('cover.jpg'));
    expect(detail.pages, isEmpty);
    expect(detail.post.uploaderName, 'Mr E');
    expect(detail.post.allTags, contains('vanilla'));

    final List<Post> pages = parseTmoHentaiReaderPages(
      '''
      <main>
      <img src="https://tmohentai.app/uploads/p1.jpg">
      <img data-src="https://tmohentai.app/uploads/p2.jpg">
      <img src="https://tmohentai.app/logo.png">
      </main>
      ''',
      slug: 'library/comic/19093/wolf-tales',
      title: 'Wolf Tales',
    );
    expect(pages, hasLength(2));
    expect(pages.first.description, contains('página 1'));
  });
}
