import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/posts.dart';

/// §327 Gallery Favourites & Bookmarks (Feeds): renamed entry,
/// segmented Favourites / Bookmarks, both across every Gallery
/// source; NSFW off hides NSFW bookmarks (and favourites in
/// the page filter).
void main() {
  test('drawer entry and page title use the new name', () {
    final destination = rootDestintations.firstWhere(
      (d) => d.path == '/feeds/gallery-favourites',
    );
    expect(
      (destination as NamedRouterDrawerDestination).name,
      'Gallery Favourites & Bookmarks',
    );
    expect(
      const NewSubmissionsPage(favourites: true).title,
      'Gallery Favourites & Bookmarks',
    );
  });

  test('bookmarks scope is all sources, NSFW filtered', () {
    LocalPostBookmark record(String host, int id, Rating rating) =>
        LocalPostBookmark(
          host: host,
          url: 'https://$host/posts/$id',
          bookmarkedAt: DateTime.utc(2026, 12, 14),
          post: samplePost(id: id, rating: rating),
        );
    final records = [
      record('derpibooru.org', 1, Rating.s),
      record('e621.net', 2, Rating.e),
      record('furaffinity.net', 3, Rating.s),
    ];
    // Embedded Feeds view passes no host: every source.
    expect(LocalPostBookmarks.filterRecords(records).length, 3);
    expect(
      LocalPostBookmarks.filterRecords(
        records,
        nsfwHidden: true,
      ).map((r) => r.host).toSet(),
      {'derpibooru.org', 'furaffinity.net'},
    );
  });
}
