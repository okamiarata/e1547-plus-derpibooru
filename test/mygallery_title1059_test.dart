import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const String mhg = 'https://myhentaigallery.com';
  const String mmg = 'https://mymangagallery.com';

  test('§1059 list title drops Cover of alt prefix, both hosts', () {
    for (final (String host, String prefix) in [(mhg, 'a'), (mmg, 'z')]) {
      final List<Post> posts = parseMyGalleryList('''
        <div><a href="/$prefix/21"><img alt="Cover of Wolf Tales"
          src="https://img.myhentaicomics.com/x/images/Wolf Tales/thumbnail/001.jpg"></a>
        <span>20 pages Furry</span></div>
        <div><a href="/$prefix/22"><img alt="cover of: Cover of Night"
          src="https://img.myhentaicomics.com/x/images/Cover of Night/thumbnail/001.jpg"></a>
        <span>9 pages Furry</span></div>
      ''', host);
      expect(posts.map((p) => p.description), ['Wolf Tales', 'Cover of Night']);
    }
  });

  test('§1059 detail and pages carry clean title', () {
    final detail = parseMyGalleryDetail(
      '''
      <h1>Cover of Seedbed – Hentai Manga Comics – My Manga Gallery</h1>
      <img src="https://img.myhentaicomics.com/mmg/images/Seedbed/thumbnail/001.jpg">
    ''',
      mmg,
      522,
    );
    expect(detail.post.description, 'Seedbed');
    expect(detail.pages.single.description, 'Seedbed — página 1');
    expect(myGalleryCleanTitle('  Cover of  Wolf Tales '), 'Wolf Tales');
    expect(myGalleryCleanTitle('Wolf Tales'), 'Wolf Tales');
  });

  test('§1059 prohibited still dropped with Cover of alt', () {
    final List<Post> posts = parseMyGalleryList('''
      <div><a href="/a/23"><img alt="Cover of Loli Tales"
        src="https://img.myhentaicomics.com/x/images/Loli Tales/thumbnail/001.jpg"></a>
      <span>9 pages Furry</span></div>
    ''', mhg);
    expect(posts, isEmpty);
  });
}
