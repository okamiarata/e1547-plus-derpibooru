import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§995 preset Manga-only, guest+web session, no API key', () {
    const String host = 'https://comix.ws';
    expect(sourcePresetForHost(host)?.name, 'Comix');
    expect(isComixHost(host), isTrue);
    expect(isComixHost('https://comix.li'), isTrue);
    expect(isMangaSeriesSource(host), isTrue);
    expect(isCommunityGallerySource(host), isFalse);
    expect(sourceGuestAllowed(host), isTrue);
    expect(sourceWebsiteSessionOnly(host), isTrue);
    expect(sourceOffersApiKeyField(host), isFalse);
    expect(isKnownNonBooruHost(host), isTrue);
  });

  test('§995 list parser: title cards, chapters out, dedupe', () {
    final List<Post> posts = parseComixList('''
      <a href="/title/abc12-solo-leveling" title="Solo Leveling">
        <img src="https://comix.ws/images/covers/solo@280.jpg" alt="Solo Leveling">
      </a>
      <a href="/title/abc12-solo-leveling/99-chapter-1">
        <img src="https://comix.ws/images/covers/solo@280.jpg">
      </a>
      <a href="/title/abc12-solo-leveling">
        <img src="https://comix.ws/images/covers/dup.jpg">
      </a>
      <a href="/browse"><img src="https://comix.ws/x.jpg"></a>
    ''');
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('Solo Leveling'));
    expect(posts.single.pools, [posts.single.id]);
    // Unknown rating stays questionable, never Safe.
    expect(posts.single.rating, Rating.q);
  });

  test('§995 detail parser: initial-data, genres, chapters', () {
    final detail = parseComixDetail('''
      <script id="initial-data" type="application/json">
      {"queries":[{"state":{"data":{
        "title":"Solo Leveling","synopsis":"Hunters.",
        "content_rating":"suggestive",
        "poster":{"medium":"/images/covers/solo@280.jpg",
                  "large":"/images/covers/solo.jpg"},
        "genres":[{"id":1,"title":"Action"}],
        "authors":[{"name":"Chugong"}]
      }}}]}
      </script>
      <a href="/title/abc12-solo-leveling/101-chapter-2">Chapter 2</a>
      <a href="/title/abc12-solo-leveling/100-chapter-1">Chapter 1</a>
      <a href="/title/zz999-other/1-chapter-1">Other</a>
    ''', const ComixRef(hid: 'abc12', slug: 'solo-leveling'));
    expect(detail.post.description, contains('Solo Leveling'));
    expect(detail.post.rating, Rating.q);
    expect(detail.post.allTags, contains('action'));
    expect(detail.post.uploaderName, 'Chugong');
    expect(detail.chapters, hasLength(2));
    expect(detail.post.relationships.children, [
      for (final Post c in detail.chapters) c.id,
    ]);
    expect(comixChapterPathForId(detail.chapters.first.id), '101-chapter-2');
  });

  test('§995 rating map and routes distinct', () {
    expect(comixRating('safe'), Rating.s);
    expect(comixRating('suggestive'), Rating.q);
    expect(comixRating('erotica'), Rating.e);
    expect(comixRating('pornographic'), Rating.e);
    expect(comixRating(null), Rating.q);
    expect(comixListUrl('', 1), 'https://comix.ws/');
    expect(comixListUrl('', 2), 'https://comix.ws/browse?page=2');
    expect(comixListUrl('order:score', 1), 'https://comix.ws/browse');
    expect(
      comixListUrl('solo leveling', 2),
      'https://comix.ws/browse?keyword=solo+leveling&page=2',
    );
  });

  test('§995 reader parser: pages in, covers out', () {
    final List<Post> pages = parseComixReader(
      '''
      <img src="https://cdn.example.test/p1.webp">
      <img src="https://comix.ws/images/covers/solo@280.jpg">
      <img data-src="https://cdn.example.test/p2.webp">
      ''',
      ref: const ComixRef(hid: 'abc12', slug: 'solo-leveling'),
      chapter: '100-chapter-1',
    );
    expect(pages, hasLength(2));
    expect(pages.first.file, contains('p1.webp'));
  });
}
