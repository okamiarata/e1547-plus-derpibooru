import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1460 tag tap keeps exact href slug, both sisters', () {
    parseVerComicsPornoDetail('''
      <main><h1>Wolf Tales</h1>
      <a class="pp-tag" href="https://vercomicsporno.com/tags/furry-xxx/">#Furry</a>
      <a class="pp-tag" href="https://vercomicsporno.com/tags/artista-mr-e/">#Artista: Mr E</a>
      <div class="pp-comic-content">
        <img src="https://vercomicsporno.com/wp-content/uploads/p1.jpg">
      </div></main>
    ''', 'wolf-tales-1460');
    expect(
      verTagSearchTag('https://vercomicsporno.com', 'general', 'furry'),
      'tag:furry-xxx',
    );
    expect(
      verComicsPornoListUrl(
        verTagSearchTag('https://vercomicsporno.com', 'general', 'furry'),
        1,
      ),
      'https://vercomicsporno.com/tags/furry-xxx/',
    );
    // Artist chip lives under /tags/, never guessed /artistas/.
    expect(
      verTagSearchTag('https://vercomicsporno.com', 'artist', 'mr_e'),
      'tag:artista-mr-e',
    );

    parseVerMangaPornoDetail('''
      <main><h1>Lizbeth</h1>
      <a rel="tag" href="https://vermangasporno.com/tags/furry-xxx/">#Furry</a>
      <a href="https://vermangasporno.com/etiquetas/espanol/">Español</a>
      <div class="pp-comic-content">
        <img src="https://vermangasporno.com/wp-content/uploads/p1.jpg">
      </div></main>
    ''', 'lizbeth-1460');
    expect(
      verTagSearchTag('https://vermangasporno.com', 'general', 'furry'),
      'tag:furry-xxx',
    );
    // Accent label keeps its href slug, never c-mic style guess.
    expect(
      verTagSearchTag('https://vermangasporno.com', 'general', 'espa_ol'),
      'tag:espanol',
    );
    // Unlearned tag still routes by label (no regression).
    expect(
      verTagSearchTag('https://vercomicsporno.com', 'general', 'zebra'),
      'tag:zebra',
    );
  });

  test('§1460 list card chips learn href slug too', () {
    parseVerComicsPornoList('''
      <article class="pp-card"><a href="https://vercomicsporno.com/wolf-1460">
        <img src="https://vercomicsporno.com/wp-content/uploads/w.jpg">
        <h3 class="pp-card-title">Wolf</h3></a>
        <a class="pp-tag" href="https://vercomicsporno.com/tags/kemono-xxx/">#Kemono</a>
      </article>
    ''');
    expect(
      verTagSearchTag('https://vercomicsporno.com', 'general', 'kemono'),
      'tag:kemono-xxx',
    );
  });
}
