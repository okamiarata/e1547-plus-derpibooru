import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §765 (Okami 2026-12-20 00:29 CST, HAR
/// newgrounds-home-categories): Home cards showed the
/// NG logo / ⚠, author «Newgrounds» and raw entities.
void main() {
  setUpAll(initializeTestApp);

  test('§765 social art card: real thumb, path author, decoded title', () {
    final String filler = '<script>${'x' * 3000}</script>';
    final List<Post> posts = newgroundsPostsFromSocialHtml('''
      <img src="https://img.ngfiles.com/themes/100/bg.webp" alt="theme">
      <img src="https://art.ngfiles.com/medium_views/1/a.webp" itemprop="image">
      $filler
      <a class="portal-feed-large-title" href="https://www.newgrounds.com/art/view/viejillox/for-you-3" title="For you &lt;3">For you &lt;3</a>
      <a href="https://okamiarata.newgrounds.com/favorites">fav</a>
      <a href="https://www.newgrounds.com/art/view/viejillox/sexy-art">Sexy Art - &quot;Golden&quot;</a>
    ''');
    expect(posts, hasLength(2));
    expect(posts.first.preview, 'https://art.ngfiles.com/medium_views/1/a.webp');
    expect(posts.first.uploaderName, 'viejillox');
    expect(posts.first.description, 'For you <3');
    expect(posts.last.description, 'Sexy Art - "Golden"');
    expect(posts.last.uploaderName, 'viejillox');
  });

  test('§765 portal featured card uses its picon, not the theme', () {
    final List<Post> posts = newgroundsPostsFromSocialHtml('''
      <img src="https://img.ngfiles.com/themes/100/bg.webp">
      <a href="https://www.newgrounds.com/portal/view/1066895" title="Super Present Swap">
        <h4>Super Present Swap</h4>
        <img src="https://picon.ngfiles.com/1066000/flash_1066895_medium.webp" alt="Super Present Swap">
      </a>
    ''');
    expect(posts.single.preview,
        'https://picon.ngfiles.com/1066000/flash_1066895_medium.webp');
    expect(posts.single.description, contains('Super Present Swap'));
  });

  test('§765 entities decode in RSS titles too', () {
    final List<Post> posts = newgroundsPostsFromRss('''
      <rss><channel><item><title>A &quot;B&quot; &lt;3</title>
      <link>https://www.newgrounds.com/art/view/x/a</link>
      <description>d</description></item></channel></rss>
    ''');
    expect(posts.single.description, contains('A "B" <3'));
  });
}
