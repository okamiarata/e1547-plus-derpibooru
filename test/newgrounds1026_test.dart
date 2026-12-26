import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1026 (Okami 2026-12-25 20:05 CST): «En newgrounds
/// algunos posts salen cortados» — a wide art work
/// painted as a square centre crop in the detail.
void main() {
  setUpAll(initializeTestApp);

  test('§1026 cropped art card needs its page, full art does not', () {
    // Card whose window missed the tiers: cropped
    // thumbnail as file, default square dimensions.
    final Post cropped = newgroundsPostsFromSocialHtml(
      '<a href="https://www.newgrounds.com/art/view/derpixon/backstage" '
      'title="BACKSTAGE"><img src="https://picon.ngfiles.com/1/'
      'backstage_card.webp"><span>By Derpixon</span></a>',
      section: 'art',
    ).single;
    expect(newgroundsArtNeedsDetail(cropped), isTrue);

    // Card carrying the original with real dimensions.
    final Post full = newgroundsPostsFromSocialHtml(
      '<div><img src="https://art.ngfiles.com/medium_views/1/a.webp" '
      'data-smart-scale="3200,1800">'
      r'<script>ngImageViewer("https:\/\/art.ngfiles.com\/images\/1\/a.png")</script></div>'
      '<a href="https://www.newgrounds.com/art/view/derpixon/backstage" '
      'title="BACKSTAGE"><span>By Derpixon</span></a>',
      section: 'art',
    ).single;
    expect(full.file, contains('/images/'));
    expect(newgroundsArtNeedsDetail(full), isFalse);

    // Portal/audio partials are not art-detail posts.
    final Post movie = newgroundsPostsFromSocialHtml(
      '<a href="https://www.newgrounds.com/portal/view/42" '
      'title="m"><img src="https://picon.ngfiles.com/1/m.webp"></a>',
      section: 'movies',
    ).single;
    expect(newgroundsArtNeedsDetail(movie), isFalse);
  });

  test('§1026 art page names original, rendition and real size', () {
    final art = newgroundsArtFromPageHtml(
      '<img src="https://art.ngfiles.com/medium_views/8226000/'
      '8226622_1_derpixon_backstage.webp?f1" itemprop="image" '
      'data-smart-scale="3200,1800">'
      r'<script>ngImageViewer("https:\/\/art.ngfiles.com\/images\/8226000\/8226622_1_derpixon_backstage.png?f1")</script>',
    );
    expect(art?.file, contains('/images/'));
    expect(art?.preview, contains('/medium_views/'));
    expect(art?.width, 3200);
    expect(art?.height, 1800);

    // Bot wall / removed work names nothing: caller
    // keeps the card, never worse.
    expect(newgroundsArtFromPageHtml('<html>verify</html>'), isNull);
  });

  test('§1026 detail fetch wired on every sister surface', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('newgroundsArtNeedsDetail(cached)'));
    expect(client, contains('newgroundsArtFromPageHtml'));
    for (final String path in [
      'lib/post/widget/detail/gallery.dart',
      'lib/post/widget/detail/loading.dart',
    ]) {
      expect(
        File(path).readAsStringSync(),
        contains('newgroundsArtNeedsDetail'),
        reason: path,
      );
    }
  });
}
