import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1454 (Okami 2027-01-02 10:07 CST): «Obvio solo
/// fuentes con pools como e621, derpibooru, furaffinity
/// y asi» — dual solo-pools in Manga/Series.
void main() {
  const List<String> poolsOnly = [
    // Native pools.
    'https://e621.net',
    'https://e926.net',
    'https://blep.art',
    'https://danbooru.donmai.us',
    'https://derpibooru.org',
    'https://tantabus.ai',
    'https://furbooru.org',
    // Synthetic pools already wired on the Pools page.
    'https://furaffinity.net',
    'https://deviantart.com',
    'https://yerf.metafur.org',
    'https://www.pixiv.net',
    'https://www.wilddream.net',
    'https://sofurry.com',
    'https://www.f-list.net',
    'https://www.newgrounds.com',
    'https://pawchive.pw',
    'https://itch.io',
    'https://itaku.ee',
  ];

  test('§1454 pools sources list in Gallery and Manga solo-pools', () {
    for (final String host in poolsOnly) {
      expect(isPoolsOnlyDualSource(host), isTrue, reason: host);
      expect(isMangaSeriesSource(host), isFalse, reason: host);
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

  test('§1454 sources without pools never enter Manga', () {
    const List<String> noPools = [
      'https://www.tumblr.com',
      'https://www.pawpalz.us',
      'https://hanime.tv',
      'https://booth.pm',
      'https://anthro.art',
      'https://bsky.app',
      'https://inkbunny.net',
      'https://www.weasyl.com',
      'https://rule34.xxx',
      'https://sheezy.art',
      'https://picarto.tv',
    ];
    for (final String host in noPools) {
      expect(isPoolsOnlyDualSource(host), isFalse, reason: host);
      expect(
        galleryVariantSourceVisible(host, mangaMode: true),
        isFalse,
        reason: host,
      );
      expect(
        galleryVariantSourceVisible(host, mangaMode: false),
        isTrue,
        reason: host,
      );
    }
  });

  test('§1454 native Manga and §992 duals are not solo-pools', () {
    const List<String> full = [
      'https://mangadex.org',
      'https://toonkotsu.com',
      'https://nhentai.net',
      'https://e-hentai.org',
      'https://exhentai.org',
    ];
    for (final String host in full) {
      expect(isPoolsOnlyDualSource(host), isFalse, reason: host);
      expect(
        galleryVariantSourceVisible(host, mangaMode: true),
        isTrue,
        reason: host,
      );
    }
  });

  test('§1454 every pools-only preset lists in Manga Add source', () {
    final List<SourcePreset> mangaPresets = [
      for (final SourcePreset preset in sourcePresets)
        if (galleryVariantSourceVisible(preset.host, mangaMode: true)) preset,
    ];
    for (final String host in [
      'https://e621.net',
      'https://derpibooru.org',
      'https://furaffinity.net',
    ]) {
      expect(
        mangaPresets.any((preset) => preset.host == host),
        isTrue,
        reason: host,
      );
    }
    expect(
      mangaPresets.any((preset) => preset.host == 'https://www.tumblr.com'),
      isFalse,
    );
  });
}
