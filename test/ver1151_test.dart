import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1151 detail tags every spelling, artist bracket, related out', () {
    final detail = parseVerMangaPornoDetail('''
      <html><head>
      <meta property="article:tag" content="Furry Hentai">
      <meta name="keywords" content="kemono, doujinshi">
      <script type="application/ld+json">
      {"keywords":"big breasts, furry hentai"}</script>
      </head><body><main>
      <h1>(Kemoket 12) [Inu no Genboku (Shiitaken)] Lizbeth-san</h1>
      <a rel="tag" href="https://vermangasporno.com/tags/furry-xxx/">#Furry</a>
      <a href="https://vermangasporno.com/etiquetas/espanol/">Español</a>
      <div class="pp-comic-content">
        <img src="https://vermangasporno.com/wp-content/uploads/p1.jpg">
      </div>
      <article class="pp-card">
        <a class="pp-tag" href="https://vermangasporno.com/tags/related-only/">#RelatedOnly</a>
        <a href="https://vermangasporno.com/doujins/rel/">
        <img src="https://vermangasporno.com/wp-content/uploads/rel.jpg"></a>
      </article>
      </main></body></html>
    ''', 'lizbeth');
    expect(detail.post.allTags, contains('furry'));
    expect(detail.post.allTags, contains('furry_hentai'));
    expect(detail.post.allTags, contains('kemono'));
    expect(detail.post.allTags, contains('big_breasts'));
    expect(detail.post.allTags, isNot(contains('relatedonly')));
    expect(detail.post.uploaderName, 'Shiitaken');
    expect(detail.pages.single.allTags, contains('furry'));
    expect(detail.pages.single.uploaderName, 'Shiitaken');
  });

  test('§1151 Artista chip + plain tag anchor merge, card chips', () {
    final detail = parseVerComicsPornoDetail('''
      <main><h1>Wolf Tales</h1>
      <a class="pp-tag" href="https://vercomicsporno.com/tags/artista-mr-e/">#Artista: Mr E</a>
      <a href="https://vercomicsporno.com/tags/zebra/">Zebra</a>
      <div class="pp-comic-content">
        <img src="https://vercomicsporno.com/wp-content/uploads/p1.jpg">
      </div></main>
    ''', 'wolf-tales');
    expect(detail.post.allTags, contains('zebra'));
    expect(detail.post.uploaderName, 'Mr E');

    final List<Post> list = parseVerMangaPornoList('''
      <article class="pp-card"><a href="https://vermangasporno.com/doujins/wolf/">
        <img src="https://vermangasporno.com/wp-content/uploads/w.jpg">
        <h3 class="pp-card-title">Wolf</h3></a>
        <a class="pp-tag" href="https://vermangasporno.com/tags/furry/">#Furry</a>
        <a class="pp-tag" href="https://vermangasporno.com/tags/artist-mr-e/">#Artist: Mr E</a>
      </article>
    ''');
    expect(list.single.allTags, contains('furry'));
    expect(list.single.uploaderName, 'Mr E');
  });

  test('§1151 tag tap routes to site tag/artist page', () {
    expect(
      verTagSearchTag('https://vermangasporno.com', 'general', 'furry_xxx'),
      'tag:furry_xxx',
    );
    expect(
      verMangaPornoListUrl('tag:furry_xxx', 1),
      'https://vermangasporno.com/tags/furry-xxx/',
    );
    expect(
      verTagSearchTag('https://vermangasporno.com', 'artist', 'shiitaken'),
      'tag:artist-shiitaken',
    );
    // §1460: the chip href learned above wins —
    // /tags/artista-mr-e/, never guessed /artistas/.
    expect(
      verTagSearchTag('https://vercomicsporno.com', 'artist', 'mr_e'),
      'tag:artista-mr-e',
    );
    expect(
      verComicsPornoListUrl('artist:mr_e', 1),
      'https://vercomicsporno.com/artistas/mr-e/',
    );
  });
}
