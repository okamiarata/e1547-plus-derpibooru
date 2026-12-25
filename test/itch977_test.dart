import 'package:e1547/post/data/itch.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§977 mods/misc categories and stacked tags', () {
    expect(
      itchListingUrl(itchSearchQuery('category:mods'), page: 1),
      'https://itch.io/game-mods/new-and-popular',
    );
    expect(
      itchListingUrl(itchSearchQuery('category:other'), page: 1),
      'https://itch.io/misc/new-and-popular',
    );
    expect(
      itchListingUrl(itchSearchQuery('tag:adult tag:furry tag:lgbt'), page: 1),
      'https://itch.io/games/tag-adult/tag-furry/tag-lgbt',
    );
  });

  test('§977 feed filters ride /my-feed', () {
    expect(
      itchListingUrl(itchSearchQuery('itch:feed'), page: 1),
      'https://itch.io/my-feed?filter=new_games',
    );
    expect(itchSearchQuery('itch:posts').feedFilter, 'posts');
    expect(itchSearchQuery('itch:collections').feedFilter, 'collections');
    expect(itchSearchQuery('itch:hot').feedFilter, 'ratings');
  });

  test('§977 listing JSON content and feed cursor parse', () {
    const String card =
        '<div class="game_cell" data-game_id="42">'
        '<a class="title game_link" href="https://dev.itch.io/game">G</a>'
        '<div class="game_author"><a href="https://dev.itch.io/">dev</a>'
        '</div></div>';
    final parsed = itchPostsFromListingJson({
      'num_items': 1,
      'content': card,
      'next_page': 123,
    });
    expect(parsed.posts.single.id, 42);
    expect(parsed.nextCursor, 123);
    expect(itchFeedCursorFromHtml('<a href="?from_event=456">next</a>'), 456);
  });

  test('§977 add-to-collection form finds Favorites', () {
    const String form =
        '<form><input name="csrf_token" value="tok">'
        '<select name="collection[id]">'
        '<option value="7">Favorites (2)</option>'
        '<option value="9">Other (3)</option></select></form>';
    final parsed = itchAddToCollectionForm(form);
    expect(parsed.csrf, 'tok');
    expect(parsed.favoritesId, 7);
  });
}
