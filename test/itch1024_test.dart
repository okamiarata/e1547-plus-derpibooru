import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1024 Reading chip is comics + books, Hot plain', () {
    final ItchSearchQuery hot = itchSearchQuery('order:score type:reading');
    expect(itchListingUrl(hot, page: 1), 'https://itch.io/comics');
    expect(hot.alsoPaths, ['/books']);
    final ItchSearchQuery home = itchSearchQuery('type:reading');
    expect(
      itchListingUrl(home, page: 1),
      'https://itch.io/comics/new-and-popular',
    );
    expect(home.alsoPaths, ['/books/new-and-popular']);
  });

  test('§1024 other chips map to HAR shops, never search terms', () {
    expect(
      itchListingUrl(itchSearchQuery('order:score type:music'), page: 1),
      'https://itch.io/soundtracks',
    );
    expect(
      itchListingUrl(itchSearchQuery('order:score type:web'), page: 1),
      'https://itch.io/games',
    );
    expect(
      itchListingUrl(itchSearchQuery('order:score type:image'), page: 1),
      'https://itch.io/game-assets',
    );
    // Video has no itch shop: plain Hot listing, no invented
    // route and no `type:video` search term.
    expect(
      itchListingUrl(itchSearchQuery('order:score type:video'), page: 1),
      'https://itch.io/feed?filter=ratings',
    );
  });

  test('§1024 chip handler writes the token for itch', () {
    final String page = File(
      'lib/post/widget/search/page.dart',
    ).readAsStringSync();
    expect(page, contains('isItchHost(client.identity.host)'));
    expect(page, contains("GalleryContentType.reading => 'type:reading'"));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('translated.alsoPaths'));
  });
}
