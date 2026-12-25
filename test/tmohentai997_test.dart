import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§997 preset Manga-only, NSFW, guest+web session, no API key', () {
    const String host = 'https://tmohentai.app';
    expect(sourcePresetForHost(host)?.name, 'TMOHentai');
    expect(isTmoHentaiHost(host), isTrue);
    expect(isMangaSeriesSource(host), isTrue);
    expect(isCommunityGallerySource(host), isFalse);
    expect(isNsfwClassifiedSourceHost(host), isTrue);
    expect(sourceGuestAllowed(host), isTrue);
    expect(sourceWebsiteSessionOnly(host), isTrue);
    expect(sourceOffersApiKeyField(host), isFalse);
    expect(isKnownNonBooruHost(host), isTrue);
  });

  test('§997 list parser: cards, filter routes out, prohibited out', () {
    final List<Post> posts = parseTmoHentaiList('''
      <a href="/library/comic/19093/wolf-tales-espanol" title="Wolf Tales">
        <img src="https://tmohentai.app/uploads/wolf.jpg" alt="Wolf Tales">
      </a>
      <a href="/filter/vanilla"><img src="https://x.test/v.jpg"></a>
      <a href="/filter/lolicon"><img src="https://x.test/a.jpg"></a>
      <a href="/library/comic/19094/comic-lolicon">
        <img src="https://x.test/b.jpg" alt="lolicon comic">
      </a>
      <a href="/library/comic/19093/wolf-tales-espanol"><img src="https://x.test/d.jpg"></a>
    ''');
    expect(posts, hasLength(1));
    expect(posts.single.rating, Rating.e);
    expect(posts.single.description, contains('Wolf Tales'));
    expect(posts.single.pools, [posts.single.id]);
    expect(
      tmoHentaiSlugForId(posts.single.id),
      'library/comic/19093/wolf-tales-espanol',
    );
  });

  test('§997 detail parser: filter tags, autor, pages as children', () {
    final detail = parseTmoHentaiDetail('''
      <article><h1>Wolf Tales Español</h1>
      <a href="/filter/vanilla">Vanilla</a>
      <a href="/autor/mr-e">Mr E</a>
      <img src="https://tmohentai.app/uploads/p1.jpg">
      <img data-src="https://tmohentai.app/uploads/p2.jpg">
      <img src="https://tmohentai.app/logo.png">
      </article>
    ''', 'library/comic/19093/wolf-tales-espanol');
    expect(detail.pages, hasLength(2));
    expect(detail.post.allTags, contains('vanilla'));
    expect(detail.post.uploaderName, 'Mr E');
    expect(detail.post.relationships.children, [
      for (final Post p in detail.pages) p.id,
    ]);
  });

  test('§997 routes: home, filter tag, thematic, pagination', () {
    expect(tmoHentaiListUrl('', 1), 'https://tmohentai.app/');
    // §1000: no invented /page/N/; page 2 follows the
    // listing's own next link, so page one is returned.
    expect(tmoHentaiListUrl('', 2), 'https://tmohentai.app/');
    expect(
      tmoHentaiListUrl('tag:vanilla', 2),
      'https://tmohentai.app/filter/vanilla/',
    );
    expect(
      tmoHentaiListUrl('vanilla', 1),
      'https://tmohentai.app/filter/vanilla/',
    );
  });
}
