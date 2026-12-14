import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§325 Gallery drawer order by divider sections, no names', () {
    final List<String?> paths = [
      for (final destination in rootDestintations) destination.path,
    ];
    int at(String path) => paths.indexOf(path);

    // Discovery: Home, Hot, Pools, Pixiv New, Yerf Artists, Search.
    expect(at('/'), lessThan(at('/hot')));
    expect(at('/hot'), lessThan(at('/pools')));
    expect(at('/pools'), lessThan(at('/newest-by-users')));
    expect(at('/newest-by-users'), lessThan(at('/search')));
    expect(at('/yerf/artists'), lessThan(at('/search')));

    // Account: Profile, Favourites, Follows, Post Updates,
    // Comic Updates.
    expect(at('/search'), lessThan(at('/profile')));
    expect(at('/profile'), lessThan(at('/favorites')));
    expect(at('/favorites'), lessThan(at('/follows')));
    expect(at('/follows'), lessThan(at('/newest-followed')));
    expect(at('/newest-followed'), lessThan(at('/comic-updates')));

    // Local: Subscriptions, Bookmarks, Timeline, Comics
    // Timeline, New Submissions, New Comics.
    expect(at('/comic-updates'), lessThan(at('/subscriptions')));
    expect(at('/subscriptions'), lessThan(at('/bookmarks')));
    expect(at('/bookmarks'), lessThan(at('/timeline')));
    expect(at('/timeline'), lessThan(at('/gallery/comics-timeline')));
    expect(
      at('/gallery/comics-timeline'),
      lessThan(at('/gallery/new-submissions')),
    );
    expect(at('/gallery/new-submissions'), lessThan(at('/gallery/new-comics')));

    // Wiki / Tags and Forum last, Wiki first.
    expect(at('/gallery/new-comics'), lessThan(at('/wiki')));
    expect(at('/wiki'), lessThan(at('/forum')));

    // Feeds order preserved between local and Wiki.
    expect(at('/new-submissions'), lessThan(at('/feeds/new-comics')));
    expect(at('/feeds/new-comics'), lessThan(at('/feeds/timeline')));
    expect(at('/feeds/timeline'), lessThan(at('/feeds/comics-timeline')));
    expect(
      at('/feeds/comics-timeline'),
      lessThan(at('/feeds/gallery-favourites')),
    );
    expect(at('/feeds/gallery-favourites'), lessThan(at('/feeds/fanbox')));

    // Divider groups per section; no section-name entries.
    String? groupOf(String path) =>
        (rootDestintations.firstWhere((destination) => destination.path == path)
                as NamedRouterDrawerDestination)
            .group;
    for (final String path in [
      '/',
      '/hot',
      '/pools',
      '/newest-by-users',
      '/yerf/artists',
      '/search',
    ]) {
      expect(groupOf(path), 'gallery-discovery', reason: path);
    }
    for (final String path in [
      '/profile',
      '/favorites',
      '/follows',
      '/newest-followed',
      '/comic-updates',
    ]) {
      expect(groupOf(path), 'gallery-account', reason: path);
    }
    for (final String path in [
      '/subscriptions',
      '/bookmarks',
      '/timeline',
      '/gallery/comics-timeline',
      '/gallery/new-submissions',
      '/gallery/new-comics',
    ]) {
      expect(groupOf(path), 'gallery-local', reason: path);
    }
    expect(groupOf('/wiki'), 'gallery-forum');
    expect(groupOf('/forum'), 'gallery-forum');

    final List<String> names = [
      for (final destination in rootDestintations)
        if (destination is NamedRouterDrawerDestination) destination.name,
    ];
    expect(names, contains('Post Updates'));
    expect(names, contains('Follows'));
    expect(names, contains('Comic Updates'));
    expect(names, isNot(contains('Followed')));
    expect(names, isNot(contains('Novedades')));
    expect(names, isNot(contains('Account')));
    expect(names, isNot(contains('Local')));
  });
}
