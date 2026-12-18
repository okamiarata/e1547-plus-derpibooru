import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§696 Picarto artwork HAR shape', () {
    final posts = picartoPostsFromArtwork({
      'data': [
        {
          'id': 'abc',
          'title': 'Piece',
          'description': 'desc',
          'category': 'Adult',
          'tags': ['Furry Art'],
          'default_image': {
            'name': '1/10/106671/artwork/uuid/large-x.jpg',
            'width': '2048',
            'height': '1024',
            'size': 123,
          },
          'thumbnail_image': {'name': '1/10/106671/artwork/uuid/thumb-x.jpg'},
          'channel': {'name': 'SomeChannel', 'avatar': 'https://x/a.png'},
          'published_at': '2026-12-18T00:00:00Z',
        },
      ],
    });
    expect(posts, hasLength(1));
    expect(posts.single.file, contains('images.picarto.tv/gallery/1/10/'));
    expect(posts.single.rating, Rating.e);
    expect(posts.single.uploaderName, 'SomeChannel');
    expect(posts.single.tags['general'], contains('furry_art'));
  });

  test('§696 ToonKotsu search HAR shape', () {
    final rows = toonkotsuSearchRows({
      'items': [
        {
          'id': 'wabc123',
          'title': 'Beastars',
          'cover': 'https://img.toonkotsu.com/api/cover/wabc123/x.jpg',
          'authors': ['Paru'],
          'tagNames': ['Drama'],
          'suggestive': true,
          'rating': 7.99,
        },
      ],
      'total': 1,
    });
    final post = toonkotsuPostFromSeries(rows.single);
    expect(post, isNotNull);
    expect(post!.rating, Rating.q);
    expect(post.tags['general'], contains('drama'));
  });
}
