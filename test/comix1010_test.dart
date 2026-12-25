import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1010 HAR genre ids verified, direct route first open', () {
    // Okami 2026-12-25 14:00 CST HARs: search-categories
    // toggled every genre; detail genres objects name
    // them. 98953 is the Anthropomorphism tag.
    expect(comixGenreIdsHar, hasLength(31));
    expect(comixGenreId('Action'), 6);
    expect(comixGenreId('Hentai'), 87266);
    expect(comixGenreId('Wuxia'), 30);
    expect(
      comixListUrl('genre:action', 1),
      'https://comix.ws/browse?genres_in=6&content_rating='
      'safe,suggestive,erotica,pornographic',
    );
    expect(
      comixListUrl('genre:mecha', 2, nsfwHidden: true),
      'https://comix.ws/browse?genres_in=18&content_rating='
      'safe,suggestive&page=2',
    );
  });

  test('§1010 initial-data real item shape parses cards', () {
    // Real /api/v1/manga items: no slug field, url
    // carries it, poster {medium,large}, contentRating.
    final List<Post> posts = parseComixList('''
      <script id="initial-data">{"queries":{
        "[\\"manga\\",\\"list\\",{}]":{"items":[
          {"hid":"abc12","title":"Safe Title","url":"/title/abc12-safe-title",
           "poster":{"medium":"/images/covers/aa/bb/x@280.jpg",
                     "large":"/images/covers/aa/bb/x.jpg"},
           "contentRating":"safe","synopsis":"A story"},
          {"hid":"zz999","title":"Blocked","url":"/title/zz999-blocked",
           "poster":{"large":"/images/covers/cc/dd/y.jpg"},
           "contentRating":"pornographic",
           "synopsis":"pedophilia tag story"}
        ],"meta":{"total":2}}
      }}</script>
    ''');
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('Safe Title'));
    expect(posts.single.rating, Rating.s);
    expect(posts.single.sources.single, contains('/title/abc12-safe-title'));
  });

  test('§1010 detail query preferred, chapters from urls', () {
    final detail = parseComixDetail('''
      <script id="initial-data">{"queries":{
        "[\\"manga\\",\\"recommended\\",\\"abc12\\"]":{"items":[
          {"hid":"other","title":"Other","poster":{"large":"/images/covers/o.jpg"}}
        ]},
        "[\\"manga\\",\\"detail\\",\\"abc12\\"]":{
          "hid":"abc12","title":"Real Title","synopsis":"Syn",
          "contentRating":"suggestive",
          "poster":{"large":"/images/covers/aa/bb/x.jpg"},
          "genres":[{"id":6,"title":"Action","slug":"action"}],
          "tags":[{"id":98953,"label":"Anthropomorphism"}],
          "authors":[{"id":1,"title":"Some Author"}],
          "firstChapterUrl":"/title/abc12-real-title/111-chapter-1",
          "latestChapterUrl":"/title/abc12-real-title/222-chapter-9"
        }
      }}</script>
    ''', const ComixRef(hid: 'abc12', slug: 'real-title'));
    expect(detail.post.description, contains('Real Title'));
    expect(detail.post.rating, Rating.q);
    expect(detail.chapters, hasLength(2));
    expect(
      detail.post.tags.values.expand((t) => t),
      containsAll(['action', 'anthropomorphism']),
    );
  });

  test('§1010 reader excludes avatars and covers', () {
    final List<Post> pages = parseComixReader(
      '<img src="https://comix.ws/images/avatars/22/22212.webp">'
      '<img src="https://comix.ws/images/covers/aa/bb/x@280.jpg">'
      '<img src="https://comix.ws/images/cmm/46/page1.webp">'
      '<img src="https://lov.example.site/hi/page2.webp">',
      ref: const ComixRef(hid: 'abc12', slug: 'real-title'),
      chapter: '111-chapter-1',
    );
    expect(pages, hasLength(2));
    expect(pages.first.file, contains('/images/cmm/'));
  });
}
