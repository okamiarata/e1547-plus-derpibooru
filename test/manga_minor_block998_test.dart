import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §998 (Okami 2026-12-24 19:29 CST): «Solo hay que
/// buscar los tags de contenido para bloquear los
/// mangas y comics con contenido de menores nsfw».
void main() {
  const List<String> adult = [
    'https://vercomicsporno.com',
    'https://nhentai.net',
    'https://hentaidb.xyz',
    'https://tmohentai.app',
    'https://myhentaigallery.com',
  ];
  const List<String> mixed = [
    'https://comix.ws',
    'https://comix.li',
    'https://readcomicsonline.ru',
    'https://batcave.biz',
    'https://manga.bilibili.com',
  ];
  const List<String> existing = [
    'https://mangadex.org',
    'https://toonkotsu.com',
    'https://e-hentai.org',
    'https://exhentai.org',
    'https://tailspace.com',
  ];

  test('§998 adult archives block minor tags at any rating', () {
    for (final String host in adult) {
      for (final String tag in [
        'lolicon',
        'female:shotacon',
        'colegialas',
        'adolescentes',
        'schoolgirl',
        'menores',
        'toddlercon',
      ]) {
        expect(
          prohibitedSignals(host: host, tags: [tag], rating: Rating.s),
          isTrue,
          reason: '$host $tag',
        );
      }
      expect(isKnownNonBooruHost(host), isTrue, reason: host);
      expect(
        prohibitedSignals(
          host: host,
          tags: const ['furry', 'adult'],
          rating: Rating.e,
        ),
        isFalse,
        reason: host,
      );
    }
  });

  test('§998 mixed sources block minor+sexual, safe stays', () {
    for (final String host in mixed) {
      expect(
        prohibitedSignals(
          host: host,
          tags: const ['teen', 'hentai'],
          rating: Rating.s,
        ),
        isTrue,
        reason: host,
      );
      expect(
        prohibitedSignals(
          host: host,
          tags: const ['colegiala'],
          rating: Rating.q,
        ),
        isTrue,
        reason: host,
      );
      expect(
        prohibitedSignals(
          host: host,
          tags: const ['schoolgirl', 'slice_of_life'],
          rating: Rating.s,
        ),
        isFalse,
        reason: host,
      );
      expect(isKnownNonBooruHost(host), isTrue, reason: host);
    }
  });

  test('§998 existing Manga sources keep hard block', () {
    for (final String host in existing) {
      expect(
        prohibitedSignals(
          host: host,
          tags: const ['lolicon'],
          rating: Rating.e,
        ),
        isTrue,
        reason: host,
      );
    }
    expect(isProhibitedTag('lolicon'), isTrue);
    expect(isProhibitedTag('colegialas'), isTrue);
    expect(isProhibitedTag('furry'), isFalse);
  });
}
