import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

// §1331 enmienda (Okami 2026-12-31 19:21 CST, PC
// build §1310–§1321): «Myhentaigallery ya carga
// home y hot, pero no favoritos». Log: Home hidden
// ok posts=23, like hidden ok favorite=true, but
// Favorites hidden outcome=empty attempt=0 posts=0.
// HAR shape: #favorites is heading-only, cards in
// the following sibling .comic-listing.
void main() {
  const String headingOnly =
      '<div class="col-main">'
      '<div id="favorites" class="profile-favorites-heading">'
      '<h2>Favorites</h2></div>'
      '<div class="comic-listing"><ul class="comics-grid clear">'
      '<li class="item"><div class="comic-inner">'
      '<a href="/a/35440"><img src="https://img.myhentaicomics.com/mhc/images/Obra/thumbnail/1.jpg"></a>'
      '<div class="comic-info"><h2 class="comic-name">Obra fav</h2></div>'
      '</div></li></ul></div></div>';

  test('§1331 heading-only #favorites reads sibling listing', () {
    final String section = myGalleryFavoritesSection(headingOnly);
    expect(section, contains('/a/35440'));
    final posts = parseMyGalleryList(section, 'myhentaigallery.com');
    expect(posts, hasLength(1));
  });

  test('§1331 favorites script scopes sibling, not heading', () {
    final String script = myGalleryFavoritesScript('a');
    expect(script, contains('nextElementSibling'));
    expect(script, contains('#favorites'));
  });
}
