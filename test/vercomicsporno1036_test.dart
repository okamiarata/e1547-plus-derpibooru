import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1036 covers carry own-origin Referer + browser UA, both sisters', () {
    final Map<String, String>? comics = mediaHttpHeaders(
      'https://vercomicsporno.com/wp-content/uploads/w.jpg',
    );
    expect(comics?['Referer'], 'https://vercomicsporno.com/');
    expect(comics?['User-Agent'], contains('Mozilla/5.0'));
    expect(comics?.containsKey('Cookie'), isFalse);
    final Map<String, String>? manga = mediaHttpHeaders(
      'https://cdn.vermangasporno.com/wp-content/uploads/w.jpg',
    );
    expect(manga?['Referer'], 'https://vermangasporno.com/');
    expect(manga?['User-Agent'], contains('Mozilla/5.0'));
    expect(mediaHttpHeaders('https://example.com/w.jpg'), isNull);
  });

  test(
    '§1036 lazy pp-card cover wins over placeholder src, prohibited out',
    () {
      final List<Post> posts = parseVerComicsPornoList('''
      <article class="pp-card"><a href="https://vercomicsporno.com/wolf-tales">
        <img src="https://vercomicsporno.com/placeholder.jpg"
             data-original="https://vercomicsporno.com/wp-content/uploads/wolf.jpg">
        <h3 class="pp-card-title">Wolf Tales</h3></a></article>
      <article class="pp-card"><a href="https://vercomicsporno.com/zebra">
        <span style="background-image:url('/wp-content/uploads/zebra-cover')"></span>
        <h3 class="pp-card-title">Zebra</h3></a></article>
      <article class="pp-card"><a href="https://vercomicsporno.com/lolicon-x">
        <img data-src="https://vercomicsporno.com/wp-content/uploads/a.jpg">
        <h3 class="pp-card-title">lolicon x</h3></a></article>
    ''');
      expect(posts, hasLength(2));
      expect(
        posts.first.preview,
        'https://vercomicsporno.com/wp-content/uploads/wolf.jpg',
      );
      expect(
        posts.last.preview,
        'https://vercomicsporno.com/wp-content/uploads/zebra-cover',
      );
    },
  );

  test('§1036 pool pages: lazy/source/bg/anchor, related out, og fallback', () {
    final detail = parseVerComicsPornoDetail('''
      <main><h1>Wolf Tales</h1>
      <meta property="og:image" content="https://vercomicsporno.com/wp-content/uploads/cover.jpg">
      <div class="pp-comic-content">
        <a href="https://vercomicsporno.com/wp-content/uploads/p1-full.jpg">
          <img src="https://vercomicsporno.com/wp-content/uploads/p1.jpg"></a>
        <img src="https://vercomicsporno.com/placeholder.jpg"
             data-original="https://vercomicsporno.com/wp-content/uploads/p2.jpg">
        <picture><source srcset="https://vercomicsporno.com/wp-content/uploads/p3.jpg 600w"></picture>
        <div style="background-image:url('/wp-content/uploads/p4.jpg')"></div>
      </div>
      <article class="pp-card"><a href="https://vercomicsporno.com/rel">
        <img src="https://vercomicsporno.com/wp-content/uploads/rel.jpg"></a></article>
      </main>
    ''', 'wolf-tales');
    expect(detail.pages, hasLength(4));
    expect(detail.pages.first.file, contains('p1-full'));
    expect(detail.post.relationships.children, hasLength(4));
    final empty = parseVerComicsPornoDetail('''
      <main><h1>Solo</h1>
      <meta property="og:image" content="https://vercomicsporno.com/wp-content/uploads/cover.jpg">
      <div class="pp-comic-content"></div></main>
    ''', 'solo');
    expect(empty.pages, hasLength(1));
    expect(empty.pages.single.file, contains('cover.jpg'));
  });

  test('§1036 srcset widest candidate, sister parser same cover shape', () {
    final List<Post> posts = parseVerMangaPornoList('''
      <article class="pp-card"><a href="https://vermangasporno.com/doujins/wolf/">
        <picture><source srcset="https://vermangasporno.com/wp-content/uploads/s.jpg 150w,
          https://vermangasporno.com/wp-content/uploads/l.jpg 600w"></picture>
        <h3 class="pp-card-title">Wolf</h3></a></article>
    ''');
    expect(
      posts.single.preview,
      'https://vermangasporno.com/wp-content/uploads/l.jpg',
    );
  });
}
