import 'package:e1547/post/post.dart';
import 'package:e1547/post/widget/detail/widget/likes.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §815 Kurosearch anthro.art error, §816 Newgrounds
/// roto, §817 Tumblr duplicadas (Okami 2026-12-20).
void main() {
  setUpAll(initializeTestApp);

  test('§815 Kurosearch heart is not blocked read-only', () {
    expect(favoriteTapBlockedReadOnly('https://rule34.xxx'), isFalse);
    expect(favoriteTapBlockedReadOnly('https://kurosearch.com'), isFalse);
    expect(favoriteTapBlockedReadOnly('https://anthro.art'), isTrue);
    expect(supportsPostFavorite('https://rule34.xxx'), isTrue);
  });

  test('§816 ngfiles media carries Referer + browser UA', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://art.ngfiles.com/medium_views/1/a.webp?f1',
    );
    expect(headers?['Referer'], 'https://www.newgrounds.com/');
    expect(headers?['User-Agent'], isNotNull);
    expect(
      mediaHttpHeaders('https://picon.ngfiles.com/1/flash_1.png')?['Referer'],
      'https://www.newgrounds.com/',
    );
  });

  test('§816 social card: webp ext and real dimensions', () {
    final List<Post> posts = newgroundsPostsFromSocialHtml(
      '<img src="https://art.ngfiles.com/medium_views/8226000/a.webp?f1" '
      'itemprop="image" data-smart-scale="3200,5333" />'
      '<a href="https://www.newgrounds.com/art/view/viejillox/for-you">'
      'For you</a>',
    );
    expect(posts.single.ext, 'webp');
    expect(posts.single.width, 3200);
    expect(posts.single.height, 5333);
  });

  test('§816 Newgrounds/Tumblr/PawPalz show no heart', () {
    expect(supportsPostFavorite('https://www.newgrounds.com'), isFalse);
    expect(supportsPostFavorite('https://www.tumblr.com'), isFalse);
    expect(supportsPostFavorite('https://www.pawpalz.us'), isFalse);
  });

  test('§817 dashboard size variants collapse, largest wins', () {
    final List<Post> posts = tumblrPostsFromDashboardHtml(
      '"https://64.media.tumblr.com/abc/tumblr_x_s100x200.jpg" '
      '"https://64.media.tumblr.com/abc/tumblr_x_s1280x1920.jpg" '
      '"https://64.media.tumblr.com/abc/tumblr_x_s400x600.jpg" '
      '"https://64.media.tumblr.com/def/s540x810/y.jpg" '
      '"https://64.media.tumblr.com/def/s1280x1920/y.jpg"',
    );
    expect(posts, hasLength(2));
    expect(posts.first.file, contains('_s1280x1920'));
    expect(posts.last.file, contains('/s1280x1920/'));
  });
}
