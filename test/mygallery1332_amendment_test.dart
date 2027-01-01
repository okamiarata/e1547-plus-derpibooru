import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

// §1332 enmienda (Okami 2026-12-31 19:23 CST, PC
// build §1310–§1321): «Y my manga gallery esta
// igual, si carga home y hot pero no favoritos».
// Log 19:22 CST: Favorites Dio profile-tab empty
// posts=0 (no 403 wall on this sister) and hidden
// outcome=empty attempt=0 posts=0 seeded=3 twice
// (~13.5 s). Same shared engine as §1331
// MyHentaiGallery: #favorites heading-only, cards
// in the following sibling .comic-listing, work
// prefix z on this host. The §1331 section helper
// and script scope are host-agnostic (config =
// base+prefix only), so both Dio and hidden legs
// read the sibling here too.
void main() {
  const String headingOnly =
      '<div class="col-main">'
      '<div id="favorites" class="profile-favorites-heading">'
      '<h2>Favorites</h2></div>'
      '<div class="comic-listing"><ul class="comics-grid clear">'
      '<li class="item"><div class="comic-inner">'
      '<a href="/z/12345"><img src="https://img.mymangagallery.com/images/Obra/thumbnail/1.jpg"></a>'
      '<div class="comic-info"><h2 class="comic-name">Obra fav</h2></div>'
      '</div></li></ul></div></div>';

  test('§1332 heading-only #favorites reads sibling listing (z)', () {
    final String section = myGalleryFavoritesSection(headingOnly);
    expect(section, contains('/z/12345'));
    final posts = parseMyGalleryList(section, 'mymangagallery.com');
    expect(posts, hasLength(1));
  });

  test('§1332 favorites script scopes sibling with z prefix', () {
    final String script = myGalleryFavoritesScript('z');
    expect(script, contains('nextElementSibling'));
    expect(script, contains('#favorites'));
    expect(script, contains('/z/[0-9]+'));
  });
}
