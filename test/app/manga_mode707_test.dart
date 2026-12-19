import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§707 Manga/Series is a Gallery variant, Gallery is community', () {
    expect(DrawerMode.manga.label, 'Manga / Series');
    expect(DrawerMode.manga.isGalleryVariant, isTrue);
    expect(DrawerMode.viewer.sharesModeButtonWith(DrawerMode.manga), isTrue);
    expect(
      DrawerMode.viewer.sharesModeButtonWith(DrawerMode.streaming),
      isFalse,
    );
    expect(galleryVariantChoices(DrawerMode.values), [
      DrawerMode.viewer,
      DrawerMode.manga,
    ]);
    expect(
      drawerModeSwitcherEntries(DrawerMode.values),
      isNot(contains(DrawerMode.manga)),
    );
    expect(
      drawerModeSwitcherEntries(DrawerMode.values),
      contains(DrawerMode.viewer),
    );
  });

  test('§707 Manga/Series sources: publishers and series servers', () {
    expect(isMangaSeriesSource('https://mangadex.org'), isTrue);
    expect(isMangaSeriesSource('https://toonkotsu.com'), isTrue);
    expect(isMangaSeriesSource('https://iwiftp.yerf.org'), isTrue);
    expect(
      isMangaSeriesSource(
        'https://cloud.example.com/remote.php/dav/files/okami/Manga',
      ),
      isTrue,
    );
    expect(isMangaSeriesSource('https://www.webtoons.com'), isTrue);
    expect(isMangaSeriesSource('https://www.marvel.com'), isTrue);
    expect(isMangaSeriesSource('https://www.dc.com'), isTrue);
    expect(isCommunityGallerySource('https://furaffinity.net'), isTrue);
    expect(isCommunityGallerySource('https://e621.net'), isTrue);
    expect(isMangaSeriesSource('https://derpibooru.org'), isFalse);
  });
}
