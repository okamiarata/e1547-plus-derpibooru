import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/data/targets.dart';
import 'package:flutter_test/flutter_test.dart';

// Fixtures mirror the live guest pages verified
// 2026-12-30: Home Popular Now + New Uploads with
// ?page=N, detail /y/<id> with Pages, categorized
// tags with counts, Uploaded/Score, thumbs
// /content/<id>/t/<n>.webp and More Like This.
const String _home = '''
<html><head><title>nyiff: a friendly yiff comic reader</title></head>
<body>
<h2>Popular Now</h2>
<a href="/y/13400"><img src="/content/13400/t/1.webp" alt="Popular_One">Popular One 4</a>
<a href="/y/13401"><img src="/content/13401/t/1.webp">Popular Two 14</a>
<h2>New Uploads</h2>
<a href="/y/13472"><img src="/content/13472/t/1.webp">Arcanine x Angel Diva - Test [strayserval] 5</a>
<a href="/y/13473"><img data-src="/content/13473/t/1.webp">New Two 3</a>
<a href="/?page=2">2</a><a href="/?page=492">492</a>
</body></html>
''';

const String _detail = '''
<html><head><title>Arcanine x Angel Diva - Test [strayserval] - nyiff</title></head>
<body>
<h1>Arcanine x Angel Diva - Test [strayserval] - nyiff</h1>
<img src="/content/13472/1.webp">
<h3>#13472</h3>
<p>Pages: 5</p>
<p>Artist: <a href="/tag/strayserval">strayserval 2</a></p>
<p>Character: <a href="/tag/angel%20divina%20(coyotemailman)">angel divina (coyotemailman) 1</a></p>
<p>Species: <a href="/tag/arcanine">arcanine 93</a> <a href="/tag/canid">canid 5906</a> <a href="/tag/pokemon%20(species)">pokemon (species) 1976</a></p>
<p>General: <a href="/tag/anthro">anthro 10677</a> <a href="/tag/male%2Fmale">male/male 3880</a></p>
<p>Uploaded: 2026-12-26 05:40:35, Score: 1957.60</p>
<img src="/content/13472/t/1.webp"><img src="/content/13472/t/2.webp">
<img src="/content/13472/t/3.webp"><img src="/content/13472/t/4.webp">
<img src="/content/13472/t/5.webp">
<h2>More Like This</h2>
<a href="/y/13001"><img src="/content/13001/t/1.webp">Related One 9</a>
<a href="/y/13002"><img src="/content/13002/t/1.webp">Cub Story 3</a>
</body></html>
''';

void main() {
  test('§1188 Nyiff preset Manga guest-only, NSFW, no sign-in/API key', () {
    for (final String host in [
      'https://nyiff.net',
      'nyiff.net',
      'https://www.nyiff.net',
    ]) {
      expect(isNyiffHost(host), isTrue, reason: host);
      expect(sourceGuestOnly(host), isTrue, reason: host);
      expect(sourceGuestAllowed(host), isTrue, reason: host);
      expect(sourceWebsiteSessionOnly(host), isFalse, reason: host);
      expect(sourceOffersWebSession(host), isFalse, reason: host);
      expect(sourceOffersApiKeyField(host), isFalse, reason: host);
      expect(isMangaSeriesSource(host), isTrue, reason: host);
      expect(isCommunityGallerySource(host), isFalse, reason: host);
      expect(isNsfwClassifiedSourceHost(host), isTrue, reason: host);
      expect(sourceHiddenWhenNsfwOff(host), isTrue, reason: host);
      expect(isAdultMangaArchiveHost(host), isTrue, reason: host);
      expect(isLocalMangaStatusHost(host), isTrue, reason: host);
      expect(mangaSourceDisplayName(host), 'Nyiff', reason: host);
      expect(sourceHasProfileSection(host), isFalse, reason: host);
      expect(sourceHasFavouritesSection(host), isFalse, reason: host);
      expect(sourceHasAudioVideoContent(host), isFalse, reason: host);
    }
    expect(sourcePresetForHost('https://nyiff.net')?.name, 'Nyiff');
    // Sisters keep their real sign-in.
    expect(sourceGuestOnly('https://nhentai.net'), isFalse);
  });

  test('§1188 Home splits Popular Now from New Uploads, pagination', () {
    final parsed = parseNyiffList(_home);
    expect(parsed.popular.map((p) => p.id), [13400, 13401]);
    expect(parsed.newest.map((p) => p.id), [13472, 13473]);
    expect(parsed.maxPage, 492);
    expect(parsed.newest.first.description, contains('Arcanine x Angel Diva'));
    expect(
      parsed.newest.first.preview,
      'https://nyiff.net/content/13472/t/1.webp',
    );
    expect(parsed.newest.first.sources, ['https://nyiff.net/y/13472']);
    expect(parsed.newest.first.rating, Rating.e);
    expect(isNyiffPartialPost(parsed.newest.first), isTrue);
  });

  test('§1188 detail: pool pages, categorized tags, artist, score', () {
    final detail = parseNyiffDetail(_detail, 13472);
    expect(detail.post.id, 13472);
    expect(
      detail.post.description,
      'Arcanine x Angel Diva - Test [strayserval]',
    );
    expect(detail.post.uploaderName, 'strayserval');
    expect(detail.post.score, 1958);
    expect(detail.post.createdAt.year, 2026);
    expect(detail.post.tags['artist'], ['strayserval']);
    expect(detail.post.tags['character'], ['angel_divina_coyotemailman']);
    expect(detail.post.tags['species'], [
      'arcanine',
      'canid',
      'pokemon_species',
    ]);
    expect(detail.post.tags['general'], ['anthro', 'male_male']);
    expect(isNyiffPartialPost(detail.post), isFalse);
    expect(detail.pages, hasLength(5));
    expect(detail.pages.first.file, 'https://nyiff.net/content/13472/1.webp');
    expect(
      detail.pages.first.preview,
      'https://nyiff.net/content/13472/t/1.webp',
    );
    expect(detail.pages.last.file, 'https://nyiff.net/content/13472/5.webp');
    expect(detail.pages.first.relationships.parentId, 13472);
    expect(detail.post.relationships.children, [
      for (final Post p in detail.pages) p.id,
    ]);
    expect(detail.post.pools, [13472]);
    // Related: real cards, hard title signal dropped,
    // never pages or tags of the detail.
    expect(detail.related.map((p) => p.id), [13001]);
  });

  test('§1188 routes: Home New, Popular, tag page, no invented search', () {
    expect(nyiffListUrl('', 1), 'https://nyiff.net/');
    expect(nyiffListUrl('', 2), 'https://nyiff.net/?page=2');
    expect(nyiffListRoute('order:rank', 1).popular, isTrue);
    expect(nyiffListUrl('tag:canid', 1), 'https://nyiff.net/tag/canid');
    expect(
      nyiffListUrl('artist:strayserval', 3),
      'https://nyiff.net/tag/strayserval?page=3',
    );
    expect(
      nyiffListUrl('species:arcanine', 1),
      'https://nyiff.net/tag/arcanine',
    );
    // Tag tap round-trips the site spelling.
    parseNyiffDetail(_detail, 13472);
    expect(
      nyiffTagSearchTag('species', 'pokemon_species'),
      'tag:pokemon_species',
    );
    expect(
      nyiffListUrl('tag:pokemon_species', 1),
      'https://nyiff.net/tag/pokemon%20(species)',
    );
    // Plain words are one tag name, not a title search.
    expect(
      nyiffListUrl('angel divina', 1),
      'https://nyiff.net/tag/angel%20divina',
    );
    // Extra tag words filter, never a faked multi-tag route.
    final route = nyiffListRoute('tag:canid tag:anthro -tag:bdsm', 1);
    expect(route.url, 'https://nyiff.net/tag/canid');
    expect(route.alsoTags, ['anthro']);
    expect(route.excludeTags, ['bdsm']);
  });

  test('§1188 hard block child/young/cub compounds everywhere', () {
    for (final String tag in [
      'child',
      'young',
      'cub',
      'cubs',
      'adult_on_young',
      'nonsexualized_young',
      'adult on child',
      'underage',
      'teen',
    ]) {
      expect(nyiffTagIsProhibited(tag), isTrue, reason: tag);
    }
    for (final String tag in ['anthro', 'canid', 'youngster_fan', 'adult']) {
      expect(nyiffTagIsProhibited(tag), isFalse, reason: tag);
    }
    // Downloads/bookmarks surface: prohibitedSignals
    // blocks young compounds on this host alone.
    expect(
      prohibitedSignals(
        host: 'https://nyiff.net',
        tags: const ['anthro', 'adult_on_young'],
        rating: Rating.e,
      ),
      isTrue,
    );
    expect(
      prohibitedSignals(
        host: 'https://nyiff.net',
        tags: const ['anthro', 'canid'],
        rating: Rating.e,
      ),
      isFalse,
    );
    // A prohibited detail parses with its tags, so the
    // client/detail/pool leg can throw before painting.
    final String bad = _detail.replaceFirst(
      '<a href="/tag/anthro">anthro 10677</a>',
      '<a href="/tag/young">young 10</a>',
    );
    final detail = parseNyiffDetail(bad, 13472);
    expect(detail.post.allTags.any(nyiffTagIsProhibited), isTrue);
  });

  test('§1188 wired: heart hidden, guest card, dispatch, log leg', () {
    String read(String path) => File(path).readAsStringSync();
    final String likes = read('lib/post/widget/detail/widget/likes.dart');
    expect(likes, contains('!isNyiffHost(host)'));
    final String form = read('lib/identity/widget/form.dart');
    expect(form, contains('isNyiffHost(hostController.text)'));
    final String client = read('lib/post/data/client.dart');
    expect(client, contains('_searchNyiff'));
    expect(client, contains('_throwIfNyiff'));
    final String pool = read('lib/pool/data/client.dart');
    expect(pool, contains('_getNyiffPool'));
    expect(pool, contains('_pageNyiffPools'));
    final String tags = read('lib/post/widget/detail/widget/tags.dart');
    expect(tags, contains('nyiffTagSearchTag'));
    final String nyiff = read('lib/post/data/nyiff.dart');
    expect(nyiff, contains("Logger('Nyiff')"));
    expect(nyiff, contains('Nyiff leg'));
    // Guest-only: no session capture invented.
    final String cookie = read('lib/account/widget/cookie.dart');
    expect(cookie, isNot(contains('isNyiffHost(')));
    // Read-only: out of Submit.
    final String targets = read('lib/upload/data/targets.dart');
    expect(targets, contains('!isNyiffHost(identity.host)'));
    expect(isUploadTargetListed, isNotNull);
  });
}
