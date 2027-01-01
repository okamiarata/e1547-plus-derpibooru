import 'dart:io';

import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

// §1331 (Okami 2026-12-31 19:21 CST, PC build
// §1310–§1321 log): Home hidden ok posts=23 and
// like hidden ok favorite=true, but Favorites
// Dio profile 403 and hidden outcome=empty
// attempt=0 posts=0 twice (~13.8 s each, the
// script's 12 s deadline). The §1311 favourites
// HAR proves #favorites is heading-only; cards
// live in the following sibling .comic-listing.
const String _headingOnly =
    '<div class="col-main">'
    '<div id="favorites" class="profile-favorites-heading">'
    '<h2>Favorites</h2>'
    '<a href="/user/cuenta1/profile/random">Random favorite</a></div>'
    '<div class="comic-listing"><ul class="comics-grid clear">'
    '<li class="item"><div class="comic-inner">'
    '<a href="/a/35440"><img src="https://img.myhentaicomics.com/mhc/images/Obra/thumbnail/1.jpg"></a>'
    '<div class="comic-info"><h2 class="comic-name">Obra fav</h2></div>'
    '</div></li></ul></div>'
    '<div class="pagination"><a href="/user/cuenta1/profile/2">2</a></div>'
    '</div>';

const String _panelShape =
    '<div id="favorites">'
    '<div class="item"><div class="comic-inner">'
    '<a href="/z/123"><img src="https://example.com/t.jpg"></a>'
    '</div></div></div>'
    '<div class="uploads"><a href="/z/999">Upload</a></div>';

void main() {
  test('§1331 heading-only #favorites reads sibling listing', () {
    final String section = myGalleryFavoritesSection(_headingOnly);
    expect(section, contains('/a/35440'));
    expect(section, isNot(contains('profile/random')));
    final posts = parseMyGalleryList(section, 'myhentaigallery.com');
    expect(posts, hasLength(1));
  });

  test('§1331 card-bearing section stays, uploads excluded', () {
    final String section = myGalleryFavoritesSection(_panelShape);
    expect(section, contains('/z/123'));
    expect(section, isNot(contains('/z/999')));
  });

  test('§1331 script scopes sibling and empty retries full jar', () {
    final String script = myGalleryFavoritesScript('a');
    expect(script, contains('nextElementSibling'));
    expect(script, contains("login ? 'login'"));
    final String source = File(
      'lib/post/data/mygallery.dart',
    ).readAsStringSync();
    expect(
      source,
      contains("outcome == 'empty' && attempt == attempts.length - 1"),
    );
    expect(source, isNot(contains("outcome == 'ok' || outcome == 'empty'")));
  });
}
