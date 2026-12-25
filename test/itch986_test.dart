import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§986 Home and Hot are distinct HAR routes', () {
    expect(
      itchListingUrl(itchSearchQuery(''), page: 1),
      'https://itch.io/feed?filter=new_games',
    );
    expect(
      itchListingUrl(itchSearchQuery('order:score'), page: 1),
      'https://itch.io/feed?filter=ratings',
    );
    // Following filters stay on /my-feed, never Home's /feed.
    expect(
      itchListingUrl(itchSearchQuery('itch:feed'), page: 1),
      'https://itch.io/my-feed?filter=new_games',
    );
    expect(
      itchListingUrl(itchSearchQuery('itch:hot'), page: 1),
      'https://itch.io/my-feed?filter=ratings',
    );
  });

  test('§986 category Home is new-and-popular, Hot is plain', () {
    expect(
      itchListingUrl(itchSearchQuery('category:games'), page: 1),
      'https://itch.io/games/new-and-popular',
    );
    expect(
      itchListingUrl(itchSearchQuery('category:games order:score'), page: 1),
      'https://itch.io/games',
    );
    expect(
      itchListingUrl(itchSearchQuery('category:tools'), page: 1),
      'https://itch.io/tools/new-and-popular',
    );
    expect(
      itchListingUrl(itchSearchQuery('category:tools order:score'), page: 1),
      'https://itch.io/tools',
    );
  });
  test('§986 follows recognizes saved session any casing', () {
    expect(hasItchSession({'COOKIE': 'itchio=abc'}), isTrue);
    expect(hasItchSession({'cookie': '  '}), isFalse);
    expect(hasItchSession(null), isFalse);
  });
  test('§986 search page 2 is HTML pagination', () {
    expect(
      itchListingUrl(itchSearchQuery('furry'), page: 2),
      'https://itch.io/search?q=furry&page=2',
    );
  });
}
