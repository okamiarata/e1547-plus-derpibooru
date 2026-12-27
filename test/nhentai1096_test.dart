import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1096 gallery id is never decoded as a page id', () {
    // Okami 2026-12-27 PC: Post #709426 heart POSTed
    // /galleries/70/favorite.
    final List<Post> posts = parseNhentaiList({
      'result': [
        {
          'id': 709426,
          'english_title': 'Gallery',
          'thumbnail': 'galleries/1/thumb.webp',
          'tag_ids': <int>[],
        },
      ],
    });
    expect(posts.single.id, 709426);
    expect(nhentaiGalleryIdForPage(709426), isNull);
    expect(nhentaiGalleryIdForPage(638033), isNull);
  });

  test('§1096 known page child still resolves to its gallery', () {
    final detail = parseNhentaiDetail({
      'id': 709426,
      'title': {'english': 'Gallery'},
      'cover': {'path': 'galleries/1/cover.webp'},
      'tags': [
        {'type': 'tag', 'name': 'furry'},
      ],
      'pages': [
        {'number': 1, 'path': 'galleries/1/1.webp'},
        {'number': 2, 'path': 'galleries/1/2.webp'},
      ],
    });
    expect(nhentaiGalleryIdForPage(detail.post.id), isNull);
    expect(nhentaiGalleryIdForPage(detail.pages.first.id), 709426);
    expect(nhentaiGalleryIdForPage(detail.pages.last.id), 709426);
  });
}
