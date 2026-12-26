import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1007 VerMangaPorno preset Manga-only NSFW guest+web no API key', () {
    const String host = 'https://vermangasporno.com';
    expect(sourcePresetForHost(host)?.name, 'VerMangaPorno');
    expect(isVerMangaPornoHost(host), isTrue);
    expect(isMangaSeriesSource(host), isTrue);
    expect(isCommunityGallerySource(host), isFalse);
    expect(isNsfwClassifiedSourceHost(host), isTrue);
    expect(sourceGuestAllowed(host), isTrue);
    expect(sourceGuestOnly(host), isTrue); // §1042
    expect(sourceWebsiteSessionOnly(host), isFalse);
    expect(sourceOffersApiKeyField(host), isFalse);
    expect(isKnownNonBooruHost(host), isTrue);
    expect(isAdultMangaArchiveHost(host), isTrue);
  });

  test('§1007 pp-card list both sites, prohibited out', () {
    final List<Post> manga = parseVerMangaPornoList('''
      <article class="pp-card"><a class="pp-card-link"
        href="https://vermangasporno.com/doujins/wolf-tales/">
        <span class="pp-card-img"><img src="https://vermangasporno.com/wp-content/uploads/w.jpg" alt="Portada de Wolf Tales">
        <span class="pp-card-pages">20 pág.</span></span>
        <h3 class="pp-card-title">[Mr E] Wolf Tales</h3></a></article>
      <article class="pp-card"><a class="pp-card-link"
        href="https://vermangasporno.com/doujins/lolicon-x/">
        <img src="https://vermangasporno.com/wp-content/uploads/a.jpg">
        <h3 class="pp-card-title">lolicon x</h3></a></article>
      <a href="https://vermangasporno.com/tags/furry-xxx/"><img src="https://x.test/t.jpg"></a>
    ''');
    expect(manga, hasLength(1));
    expect(manga.single.description, contains('Wolf Tales'));
    expect(
      manga.single.sources.single,
      'https://vermangasporno.com/doujins/wolf-tales/',
    );
    final List<Post> comics = parseVerComicsPornoList('''
      <article class="pp-card"><a class="pp-card-link"
        href="https://vercomicsporno.com/wolf-tales">
        <img src="https://vercomicsporno.com/wp-content/uploads/w.jpg">
        <h3 class="pp-card-title">Wolf Tales</h3></a></article>
    ''');
    expect(comics, hasLength(1));
    expect(comics.single.id, isNot(manga.single.id));
  });

  test('§1007 detail pp-tag artist, reader pages, related out', () {
    final detail = parseVerMangaPornoDetail('''
      <main><h1>[Mr E] Wolf Tales</h1>
      <a class="pp-tag" href="https://vermangasporno.com/tags/furry-xxx/">#Furry</a>
      <a class="pp-tag" href="https://vermangasporno.com/tags/artist-mr-e/">#Artist: Mr E</a>
      <div class="pp-comic-content">
        <img src="https://vermangasporno.com/wp-content/uploads/p1.jpg">
        <img src="https://vermangasporno.com/wp-content/uploads/p2.jpg">
      </div>
      <article class="pp-card"><a href="https://vermangasporno.com/doujins/rel/">
        <img src="https://vermangasporno.com/wp-content/uploads/rel.jpg"></a></article>
      </main>
    ''', 'wolf-tales');
    expect(detail.pages, hasLength(2));
    expect(detail.post.allTags, contains('furry'));
    expect(detail.post.uploaderName, 'Mr E');
  });

  test('§1007 HAR routes distinct both sites', () {
    expect(
      verMangaPornoListUrl('', 1),
      'https://vermangasporno.com/manga-hentai-xxx',
    );
    expect(
      verMangaPornoListUrl('', 3),
      'https://vermangasporno.com/manga-hentai-xxx/page/3/',
    );
    expect(
      verMangaPornoListUrl('tag:furry-xxx', 2),
      'https://vermangasporno.com/tags/furry-xxx/page/2/',
    );
    expect(
      verMangaPornoListUrl('wolf tales', 1),
      'https://vermangasporno.com/manga-hentai-xxx/?s=wolf+tales',
    );
    expect(
      verComicsPornoListUrl('artist:freckles', 3),
      'https://vercomicsporno.com/artistas/freckles/page/3/',
    );
    expect(
      verComicsPornoListUrl('tag:zebra', 1),
      'https://vercomicsporno.com/tags/zebra/',
    );
  });
}
