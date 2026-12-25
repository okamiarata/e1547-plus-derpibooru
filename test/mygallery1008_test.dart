import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const String mhg = 'https://myhentaigallery.com';
  const String mmg = 'https://mymangagallery.com';

  test('§1008 presets Manga-only, guest+web, NSFW', () {
    for (final String host in [mhg, mmg]) {
      expect(isMyGalleryHost(host), isTrue);
      expect(isMangaSeriesSource(host), isTrue);
      expect(galleryVariantSourceVisible(host, mangaMode: true), isTrue);
      expect(galleryVariantSourceVisible(host, mangaMode: false), isFalse);
      expect(sourceGuestAllowed(host), isTrue);
      expect(sourceWebsiteSessionOnly(host), isTrue);
      expect(isNsfwClassifiedSourceHost(host), isTrue);
      expect(isAdultMangaArchiveHost(host), isTrue);
    }
    expect(
      sourcePresets.where((p) => p.host == mhg || p.host == mmg).length,
      2,
    );
  });

  test('§1008 list cards, tags, prohibited dropped', () {
    final List<Post> posts = parseMyGalleryList('''
      <div><a href="/a/11"><img src="https://img.myhentaicomics.com/mhc/images/Wolf Tales/thumbnail/001.jpg"></a>
      <a href="/a/11">Wolf Tales</a><span>20 pages Furry | Vanilla</span></div>
      <div><a href="/a/12"><img src="https://img.myhentaicomics.com/mhc/images/Loli Tales/thumbnail/001.jpg"></a>
      <a href="/a/12">Loli Tales</a><span>9 pages Furry</span></div>
      <a href="/a/category/14">Furry</a>
    ''', mhg);
    expect(posts.length, 1);
    expect(posts.single.description, 'Wolf Tales');
    expect(posts.single.allTags, contains('furry'));
    expect(posts.single.pools, [posts.single.id]);
  });

  test('§1008 detail pages originals + categories + routes', () {
    final detail = parseMyGalleryDetail(
      '''
      <h1>Seedbed – Hentai Manga Comics – My Manga Gallery</h1>
      <a href="/z/category/14">Furry</a>
      <span class="js__count_favorite">13</span>
      <img src="https://img.myhentaicomics.com/mmg/images/Seedbed/thumbnail/001.jpg">
      <img src="https://img.myhentaicomics.com/mmg/images/Seedbed/thumbnail/002.jpg">
      <img src="/gfx/logo.png">
    ''',
      mmg,
      522,
    );
    expect(detail.post.description, 'Seedbed');
    expect(detail.post.favCount, 13);
    expect(detail.pages.length, 2);
    expect(detail.pages.first.file, contains('/original/001.jpg'));
    expect(detail.pages.first.preview, contains('/thumbnail/001.jpg'));

    final categories = parseMyGalleryCategories('''
      <a href="/a/category/14">Furry</a>
      <a href="/a/category/52">Most Popular</a>
      <a href="/a/category/99">Lolicon</a>
    ''', mhg);
    expect(categories.map((c) => c.name), ['Furry', 'Most Popular']);

    expect(myGalleryListUrl(mhg, '', 3), '$mhg/gpage/3');
    expect(myGalleryListUrl(mhg, 'category:14', 2), '$mhg/a/category/14/2');
    expect(myGalleryListUrl(mmg, 'category:41', 1), '$mmg/z/category/41');
    expect(
      myGalleryListUrl(mhg, 'wolf tales', 2),
      '$mhg/search/2?query=wolf+tales',
    );
    expect(
      myGalleryListUrl(mhg, 'tagid:14', 2),
      '$mhg/search/2?tags%5B0%5D=14',
    );
    expect(myGalleryQueryProhibited('tag:loli'), isTrue);
    expect(myGalleryQueryProhibited('furry'), isFalse);
  });
}
