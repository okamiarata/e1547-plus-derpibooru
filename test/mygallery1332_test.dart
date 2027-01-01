import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

// §1332 (Okami 2026-12-31 19:23 CST, PC build
// §1310–§1321 log): MyMangaGallery Favorites Dio
// empty/profile-tab posts=0, hidden empty
// attempt=0 seeded=3 twice (~13.5 s, the script's
// 12 s deadline on the heading scope). Sister of
// §1331 MyHentaiGallery: #favorites is
// heading-only, cards in the following sibling
// .comic-listing, prefix z here.
void main() {
  const String headingOnlyZ =
      '<div class="col-main">'
      '<div id="favorites" class="profile-favorites-heading">'
      '<h2>Favorites</h2>'
      '<a href="/user/cuenta1/profile/random">Random favorite</a></div>'
      '<div class="comic-listing"><ul class="comics-grid clear">'
      '<li class="item"><div class="comic-inner">'
      '<a href="/z/777"><img src="https://img.myhentaicomics.com/mmg/images/Obra/thumbnail/1.jpg" alt="Cover of Obra fav"></a>'
      '</div></li></ul></div>'
      '<div class="pagination"><a href="/user/cuenta1/profile/2">2</a></div>'
      '</div>';

  test('§1332 MyManga heading-only #favorites reads sibling /z/ listing', () {
    final String section = myGalleryFavoritesSection(headingOnlyZ);
    expect(section, contains('/z/777'));
    expect(section, isNot(contains('profile/random')));
    final posts = parseMyGalleryList(section, 'mymangagallery.com');
    expect(posts, hasLength(1));
    expect(posts.single.description, 'Obra fav');
  });

  test('§1332 empty favourites never borrows later chrome cards', () {
    const String empty =
        '<div id="favorites" class="profile-favorites-heading">'
        '<h2>Favorites</h2></div>'
        '<div class="comic-listing"><p>No favorites yet</p></div>'
        '<div class="latest-comments"><h2>Latest Comments</h2>'
        '<a href="/z/999"><img src="https://img.myhentaicomics.com/mmg/images/X/thumbnail/1.jpg"></a></div>';
    final String section = myGalleryFavoritesSection(empty);
    expect(section, isNot(contains('/z/999')));
    expect(parseMyGalleryList(section, 'mymangagallery.com'), isEmpty);
  });

  test('§1332 script scopes sibling for prefix z, stops at chrome', () {
    final String script = myGalleryFavoritesScript('z');
    expect(script, contains('nextElementSibling'));
    expect(script, contains('/z/[0-9]+'));
    expect(script, contains('latest comments|recommended|uploads|pagination'));
  });
}
