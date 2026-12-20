import 'package:e1547/post/post.dart';
import 'package:e1547/post/widget/detail/widget/likes.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §814 (Okami 2026-12-20 14:30 CST): «Hanime images no
/// deja dar like y la imagen abre el thumbnail». Card
/// markup from HAR hanime-gallery: anchor = full image,
/// img = `_200` thumbnail with real width/height/alt.
void main() {
  setUpAll(initializeTestApp);

  test('§814 card opens the full image, not the thumbnail', () {
    final List<Post> posts = hanimePostsFromImagesPage(
      '<a href="https://cu-images.imageg.top/0/0/1/x.webp" '
      'target="_blank"><div><img src="https://cu-images.imageg.top'
      '/0/0/1/x_200.webp" alt="Community image by zherook" '
      'width="1918" height="2047">'
      '<span title="Channel: #furry">#furry</span></div></a>'
      // JSON-embedded pair of the same card: no duplicate.
      '"https://cu-images.imageg.top/0/0/1/x.webp"'
      '"https://cu-images.imageg.top/0/0/1/x_200.webp"',
      host: 'hanime.tv',
    );
    expect(posts, hasLength(1));
    final Post post = posts.single;
    expect(post.file, 'https://cu-images.imageg.top/0/0/1/x.webp');
    expect(post.sample, post.file);
    expect(post.preview, 'https://cu-images.imageg.top/0/0/1/x_200.webp');
    expect(post.width, 1918);
    expect(post.height, 2047);
    expect(post.uploaderName, 'zherook');
    expect(post.tags['general'], containsAll(['hanime', 'furry']));
  });

  test('§814 thumbnail without anchor still derives the full image', () {
    final List<Post> posts = hanimePostsFromImagesPage(
      '<img src="https://cu-images.imaged.top/0/0/1/a_200.webp" alt="A">',
      host: 'hanime.tv',
    );
    expect(posts.single.file, 'https://cu-images.imaged.top/0/0/1/a.webp');
    expect(posts.single.preview, contains('_200.webp'));
  });

  test('§814 Hanime images show no heart (no site like, §800)', () {
    expect(supportsPostFavorite('https://hanime.tv'), isFalse);
    // Siblings with a real like keep theirs.
    expect(supportsPostFavorite('https://e621.net'), isTrue);
  });
}
