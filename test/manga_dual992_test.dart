import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §992 (Okami 2026-12-24 19:24 CST): E-Hentai,
/// ExHentai and Tailspace centre on community manga
/// and comics, so they appear in Manga/Series too,
/// not only in Gallery.
void main() {
  // §1455: Tailspace left the full-dual class; in
  // Manga it is solo-pools, Gallery complete.
  const List<String> dual = ['https://e-hentai.org', 'https://exhentai.org'];

  test('§992 dual sources list in Gallery and Manga', () {
    for (final String host in dual) {
      expect(isDualGalleryMangaSource(host), isTrue, reason: host);
      expect(isMangaSeriesSource(host), isTrue, reason: host);
      expect(isCommunityGallerySource(host), isTrue, reason: host);
      expect(
        galleryVariantSourceVisible(host, mangaMode: true),
        isTrue,
        reason: host,
      );
      expect(
        galleryVariantSourceVisible(host, mangaMode: false),
        isTrue,
        reason: host,
      );
    }
  });

  test('§992 sisters keep their single §707 variant', () {
    expect(
      galleryVariantSourceVisible('https://mangadex.org', mangaMode: true),
      isTrue,
    );
    expect(
      galleryVariantSourceVisible('https://mangadex.org', mangaMode: false),
      isFalse,
    );
    expect(
      galleryVariantSourceVisible('https://toonkotsu.com', mangaMode: true),
      isTrue,
    );
    expect(
      galleryVariantSourceVisible('https://furaffinity.net', mangaMode: false),
      isTrue,
    );
    // §1454: FurAffinity lists in Manga too now, but
    // solo-pools (chains), not as a §992 full dual.
    expect(
      galleryVariantSourceVisible('https://furaffinity.net', mangaMode: true),
      isTrue,
    );
    expect(isPoolsOnlyDualSource('https://furaffinity.net'), isTrue);
    expect(isMangaSeriesSource('https://furaffinity.net'), isFalse);
    expect(isDualGalleryMangaSource('https://mangadex.org'), isFalse);
  });

  test('§992 dual sources stay Custom Host only, no preset', () {
    for (final String host in [...dual, 'https://tailspace.com']) {
      expect(
        sourcePresets.any((preset) => preset.host == host),
        isFalse,
        reason: host,
      );
      expect(isCustomHostOnlySource(host), isTrue, reason: host);
    }
  });

  test('§992 sexual-minor hard block on all three, safe stays', () {
    for (final String host in [...dual, 'https://tailspace.com']) {
      expect(
        prohibitedSignals(host: host, tags: const ['loli'], rating: Rating.e),
        isTrue,
        reason: host,
      );
      expect(
        prohibitedSignals(
          host: host,
          tags: const ['christmas'],
          rating: Rating.e,
        ),
        isFalse,
        reason: host,
      );
    }
  });
}
