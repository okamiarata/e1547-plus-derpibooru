import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1455 (Okami 2027-01-02 10:08-10:09 CST): real and
/// synthetic pools both enter Manga, Home there shows
/// pools like a manga source, and Tailspace in Manga
/// shows only pools while Gallery stays complete.
void main() {
  test('§1455 Tailspace solo-pools in Manga, complete Gallery', () {
    const String host = 'https://tailspace.com';
    expect(isPoolsOnlyDualSource(host), isTrue);
    expect(isDualGalleryMangaSource(host), isFalse);
    expect(isMangaSeriesSource(host), isFalse);
    expect(isCommunityGallerySource(host), isTrue);
    expect(galleryVariantSourceVisible(host, mangaMode: true), isTrue);
    expect(galleryVariantSourceVisible(host, mangaMode: false), isTrue);
  });

  test('§1455 real and synthetic pools both list in Manga', () {
    for (final String host in [
      'https://e621.net',
      'https://derpibooru.org',
      'https://furaffinity.net',
      'https://www.pixiv.net',
      'https://sofurry.com',
      'https://deviantart.com',
    ]) {
      expect(isPoolsOnlyDualSource(host), isTrue, reason: host);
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

  test('§1455 E-Hentai stays full dual, no-pools stay out', () {
    expect(isDualGalleryMangaSource('https://e-hentai.org'), isTrue);
    expect(isPoolsOnlyDualSource('https://e-hentai.org'), isFalse);
    expect(isPoolsOnlyDualSource('https://www.tumblr.com'), isFalse);
    expect(
      galleryVariantSourceVisible('https://www.tumblr.com', mangaMode: true),
      isFalse,
    );
  });
}
