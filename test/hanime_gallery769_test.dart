import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §769 Hanime Gallery «without image cards»: images
/// live on cu-images.image*.top (HAR hanime-gallery).
void main() {
  setUpAll(initializeTestApp);

  test('§769 cu-images cards parse, avatars dropped', () {
    final List<Post> posts = hanimePostsFromImagesPage(
      '<img src="https://cu-images.imaged.top/0/0/1/a_200.webp" alt="A">'
      '<img src="https://cu-images.imagec.top/0/0/1/b_200.webp" alt="B">'
      '<img src="https://uploads.hanime-cdn.com/u/x/avatar-y.webp">'
      '<img src="https://hanime.tv/favicon.png">',
      host: 'hanime.tv',
    );
    expect(posts, hasLength(2));
    expect(posts.first.preview, contains('cu-images.imaged.top'));
  });
}
