import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1202 (Okami 2026-12-30 12:57 CST): Newgrounds
/// listings never sent the site's E/T/M/A filter, so
/// Adult cards never arrived signed in with NSFW on.
void main() {
  test('§1202 suitabilities follow the NSFW switch', () {
    expect(newgroundsSuitabilities(nsfwHidden: false), 'etma');
    expect(newgroundsSuitabilities(nsfwHidden: true), 'etm');
    final NewgroundsSection art = newgroundsSections.firstWhere(
      (s) => s.key == 'art',
    );
    expect(
      art.url(hot: false, page: 1),
      contains('suitabilities=etma'),
    );
    expect(
      art.url(hot: true, page: 2, nsfwHidden: true),
      contains('suitabilities=etm&offset=28'),
    );
    // Every section carries the filter, comics included.
    for (final NewgroundsSection s in newgroundsSections) {
      expect(s.url(hot: false, page: 1), contains('suitabilities=etma'));
      expect(
        s.url(hot: false, page: 1, nsfwHidden: true),
        contains('suitabilities=etm'),
      );
    }
  });

  test('§1202 Adult card parses Rating.e', () {
    final List<Post> posts = newgroundsPostsFromSocialHtml(
      '<div class="portalitem-art-cell"><a '
      'href="https://www.newgrounds.com/art/view/someone/adult-work" '
      'title="adult-work"><img src="https://art.ngfiles.com/'
      'thumbnails/1/1_full.webp"><div class="icons"><div '
      'class="nohue-ngicon-small-rated-a"></div></div>'
      '<h4>adult-work</h4><span>By someone</span></a></div>',
      section: 'art',
    );
    expect(posts, hasLength(1));
    expect(posts.single.rating, Rating.e);
  });
}
