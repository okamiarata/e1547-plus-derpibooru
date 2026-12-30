import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1215 amendment (Okami 2026-12-30 13:41 CST, PC
// Manga, rail showing Bookmarks with no heart):
// «Y no tiene sección de favoritos». The account
// favourites list is wired now (`fav:me` follows
// the site's own favourites nav link in the seeded
// hidden page), so the Favourites section must show
// for the whole MyGallery family, beside Bookmarks.
void main() {
  test('§1215 MyGallery family has a Favourites section', () {
    for (final String host in [
      'https://myhentaigallery.com',
      'https://mymangagallery.com',
    ]) {
      expect(sourceHasFavouritesSection(host), isTrue, reason: host);
      // Switching source keeps the section instead of
      // falling back to Home when signed in.
      expect(
        gallerySectionAvailableForSource(
          '/favorites',
          host: host,
          username: 'okamiarata',
        ),
        isTrue,
        reason: host,
      );
      // Guest still gets no account section.
      expect(
        gallerySectionAvailableForSource('/favorites', host: host),
        isFalse,
        reason: host,
      );
    }
    // Guest-only sisters keep no Favourites section.
    expect(sourceHasFavouritesSection('https://nyiff.net'), isFalse);
    expect(sourceHasFavouritesSection('https://mangadex.org'), isFalse);
  });
}
