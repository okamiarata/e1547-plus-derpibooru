import 'dart:convert';

import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

/// §694 ToonKotsu (Okami 2026-12-18): toonkotsu.com
/// manga reader, Gallery alternative to MangaDex.
/// Guest JSON API + optional website session, no API
/// key; manga pools, chapters, AES-CTR reader pages;
/// read-only, out of Submit.
void main() {
  group('§694 preset and auth matrix', () {
    test('preset prefilled, guest + web session, no API key', () {
      final preset = sourcePresets.where((p) => p.name == 'ToonKotsu');
      expect(preset, hasLength(1));
      expect(preset.single.host, 'https://toonkotsu.com');
      expect(preset.single.isToonkotsu, isTrue);
      expect(sourceGuestAllowed('https://toonkotsu.com'), isTrue);
      expect(sourceWebsiteSessionOnly('https://toonkotsu.com'), isTrue);
      expect(sourceOffersApiKeyField('https://toonkotsu.com'), isFalse);
      expect(isToonkotsuHost('toonkotsu.com'), isTrue);
      expect(isToonkotsuHost('https://mangadex.org'), isFalse);
      expect(
        sourceCategoryForHost('https://toonkotsu.com'),
        SourceCategory.general,
      );
      // General source like MangaDex: not NSFW-classified
      // (ratings carry the gate per manga).
      expect(isNsfwClassifiedSourceHost('https://toonkotsu.com'), isFalse);
    });

    test('read-only: out of Submit, no heart', () {
      const identity = Identity(
        id: 1,
        host: 'https://toonkotsu.com',
        username: null,
        headers: null,
      );
      expect(isUploadTargetListed(identity), isFalse);
      expect(supportsPostFavorite('https://toonkotsu.com'), isFalse);
    });
  });

  group('§694 query translation', () {
    test('words are title search, metatags dropped', () {
      final query = toonkotsuParseQuery('anne_shirley order:score lang:es');
      expect(query.text, 'anne shirley');
      expect(query.orderScore, isTrue);
      expect(query.searchText, 'anne shirley');
    });

    test('artist/tag join search and filter locally', () {
      final query = toonkotsuParseQuery(
        'artist:Akane_Hoshikubo genre:romance -horror rating:safe',
      );
      expect(query.author, 'Akane Hoshikubo');
      expect(query.tagNames, ['romance']);
      expect(query.exclusions, ['horror']);
      expect(query.rating, 'safe');
      expect(query.searchText, contains('Akane Hoshikubo'));
    });
  });

  group('§694 series and chapter parsing', () {
    final series = <String, dynamic>{
      'code': 'w48mxwbfr',
      'title': 'Anne Shirley',
      'description': 'Anne is sent to Green Gables.',
      'authors': [
        {'name': 'Lucy Maud Montgomery'},
      ],
      'artists': ['Akane Hoshikubo'],
      'genres': ['Romance', 'Drama'],
      'type': 'Manga',
      'status': 'Completed',
      'contentRating': 'Safe',
      'score': 6.12,
    };

    test('manga post: cover by code, pool, rating, tags', () {
      final post = toonkotsuPostFromSeries(series)!;
      expect(post.file, contains('img.toonkotsu.com/api/cover/w48mxwbfr'));
      expect(post.rating, Rating.s);
      expect(post.pools, [toonkotsuPoolId('w48mxwbfr')]);
      expect(post.sources.single, 'https://toonkotsu.com/manga/w48mxwbfr');
      expect(post.uploaderName, 'Lucy Maud Montgomery');
      expect(post.tags['artist'], contains('akane_hoshikubo'));
      expect(post.allTags, contains('romance'));
      expect(post.description, contains('Anne Shirley'));
      expect(toonkotsuRefForId(post.pools!.single)?.kind, 'pool');
    });

    test('ratings map, unknown never assumed safe', () {
      expect(toonkotsuRating('Safe'), Rating.s);
      expect(toonkotsuRating('Suggestive'), Rating.q);
      expect(toonkotsuRating('Erotica'), Rating.e);
      expect(toonkotsuRating(null), Rating.q);
      expect(toonkotsuRating('???'), Rating.q);
    });

    test('chapters reading order, duplicates collapsed, group credited', () {
      final manga = toonkotsuPostFromSeries(series)!;
      final chapters = toonkotsuChapterPosts(
        [
          {
            'id': 'c2',
            'number': 2,
            'title': 'Second',
            'group': 'H. Berry Translations',
          },
          {'id': 'c1', 'number': 1, 'group': 'No group'},
          {'id': 'c2dup', 'number': 2, 'group': 'Other group'},
          {'id': 'c15', 'number': 1.5, 'volume': 1},
        ],
        manga: manga,
        code: 'w48mxwbfr',
      );
      expect(chapters, hasLength(3));
      expect(chapters.map((c) => c.description.split('\n').first), [
        'Chapter 1',
        'Vol. 1 — Chapter 1.5',
        'Chapter 2 — Second',
      ]);
      expect(chapters.last.tags['scanlator'], ['h_berry_translations']);
      expect(chapters.last.allTags, contains('chapter:2'));
      expect(toonkotsuChapterBadgeFromPost(chapters.last), 'Ch. 2');
      expect(toonkotsuKnownPost(chapters.last.id), isNotNull);
    });

    test('series parts unwrap wrapped answers', () {
      final parts = toonkotsuSeriesParts({
        'series': series,
        'chapters': [
          {'id': 'c1', 'number': 1},
        ],
      });
      expect(parts.series['code'], 'w48mxwbfr');
      expect(parts.chapters, hasLength(1));
      expect(
        toonkotsuSearchRows({
          'results': [series],
        }),
        hasLength(1),
      );
    });
  });

  group('§694 chapter pages', () {
    test('plain and encrypted page entries parse', () {
      final pages = toonkotsuPagesFromJson({
        'chapter': {
          'pages': [
            'https://img.toonkotsu.com/p1.jpg',
            {'token': 'abc123', 'k': 'a2V5', 'n': 'bm9uY2U'},
            {'url': '/cdn/e/def.bin', 'k': 'a2V5', 'n': 'bm9uY2U'},
          ],
        },
      });
      expect(pages, hasLength(3));
      expect(pages.first.encrypted, isFalse);
      expect(pages[1].url, 'https://toonkotsu.com/cdn/e/abc123.bin');
      expect(pages[1].encrypted, isTrue);
      expect(pages[2].url, 'https://toonkotsu.com/cdn/e/def.bin');
    });

    test('AES-256-CTR matches the SP 800-38A vector', () {
      List<int> hex(String value) => [
        for (int i = 0; i < value.length; i += 2)
          int.parse(value.substring(i, i + 2), radix: 16),
      ];
      final key = hex(
        '603deb1015ca71be2b73aef0857d7781'
        '1f352c073b6108d72d9810a30914dff4',
      );
      final counter = hex('f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff');
      final plain = hex('6bc1bee22e409f96e93d7e117393172a');
      final cipher = aes256CtrCrypt(plain, key: key, counter: counter);
      expect(
        cipher.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        '601ec313775789a5b7a7f504bbf3d228',
      );
      // CTR is symmetric.
      expect(aes256CtrCrypt(cipher, key: key, counter: counter), plain);
    });

    test('page decrypt: nonce + zero counter, base64url', () {
      final key = List<int>.generate(32, (i) => i);
      final nonce = List<int>.generate(8, (i) => 0xa0 + i);
      final plain = utf8.encode('fake-jpeg-page-bytes');
      final counter = [...nonce, ...List<int>.filled(8, 0)];
      final cipher = aes256CtrCrypt(plain, key: key, counter: counter);
      final decrypted = toonkotsuDecryptPage(
        cipher,
        keyBase64Url: base64Url.encode(key),
        nonceBase64Url: base64Url.encode(nonce),
      );
      expect(decrypted, plain);
      expect(toonkotsuImageExt(const [0xff, 0xd8, 0xff, 0xe0]), 'jpg');
      expect(toonkotsuImageExt(const [0x89, 0x50, 0x4e, 0x47]), 'png');
    });
  });

  group('§694 links and prohibited block', () {
    test('manga and read links parse', () {
      final manga = parseToonkotsuLink('https://toonkotsu.com/manga/w48mxwbfr');
      expect(manga?.kind, 'manga');
      expect(manga?.code, 'w48mxwbfr');
      final chapter = parseToonkotsuLink(
        'https://toonkotsu.com/read/w48mxwbfr~x~oavrumi7vprg~ch0019',
      );
      expect(chapter?.kind, 'chapter');
      expect(chapter?.code, 'w48mxwbfr');
      expect(chapter?.chapterNumber, 19);
      expect(parseToonkotsuLink('https://mangadex.org/title/x'), isNull);
    });

    test('sexual-minor signals hard-blocked, safe stays', () {
      expect(
        prohibitedSignals(
          host: 'https://toonkotsu.com',
          tags: const ['toonkotsu', 'loli'],
          rating: Rating.e,
        ),
        isTrue,
      );
      expect(
        prohibitedSignals(
          host: 'https://toonkotsu.com',
          tags: const ['toonkotsu', 'romance'],
          rating: Rating.s,
        ),
        isFalse,
      );
    });
  });
}
