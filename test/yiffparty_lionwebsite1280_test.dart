import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1280 (Okami 2026-12-31): Yiff Party (Gallery) and
// LionWebsite (Manga) were conditioned in §1189/§1218
// and never entered the preset lists, so Add source
// never showed them. HARs served 2026-12-30 prove
// guest-only for both; LionWebsite Meili needs the
// guest Bearer from /api/search_token (401 without,
// verified live), Yiff Party lists/details are the
// Next.js RSC payload (HAR form), premium blur never
// paints, hard minor block on every surface.
void main() {
  test('§1280 presets: Yiff Party Gallery only, LionWebsite Manga only', () {
    expect(
      sourcePresets.where((p) => p.name == 'Yiff Party').single.host,
      'https://yiff-party.com',
    );
    expect(
      sourcePresets.where((p) => p.name == 'LionWebsite').single.host,
      'https://h.lionwebsite.xyz',
    );
    for (final String host in ['https://yiff-party.com', 'yiff-party.com']) {
      expect(isYiffPartyHost(host), isTrue, reason: host);
      expect(isCommunityGallerySource(host), isTrue, reason: host);
      expect(isMangaSeriesSource(host), isFalse, reason: host);
      expect(
        galleryVariantSourceVisible(host, mangaMode: false),
        isTrue,
        reason: host,
      );
      expect(
        galleryVariantSourceVisible(host, mangaMode: true),
        isFalse,
        reason: host,
      );
      expect(sourceGuestOnly(host), isTrue, reason: host);
      expect(sourceGuestAllowed(host), isTrue, reason: host);
      expect(sourceOffersApiKeyField(host), isFalse, reason: host);
      expect(sourceOffersWebSession(host), isFalse, reason: host);
      expect(sourceHiddenWhenNsfwOff(host), isTrue, reason: host);
      expect(sourceCategoryForHost(host), SourceCategory.furry, reason: host);
    }
    for (final String host in [
      'https://h.lionwebsite.xyz',
      'lionwebsite.xyz',
    ]) {
      expect(isLionWebsiteHost(host), isTrue, reason: host);
      expect(isMangaSeriesSource(host), isTrue, reason: host);
      expect(isCommunityGallerySource(host), isFalse, reason: host);
      expect(
        galleryVariantSourceVisible(host, mangaMode: true),
        isTrue,
        reason: host,
      );
      expect(
        galleryVariantSourceVisible(host, mangaMode: false),
        isFalse,
        reason: host,
      );
      expect(sourceGuestOnly(host), isTrue, reason: host);
      expect(sourceGuestAllowed(host), isTrue, reason: host);
      expect(sourceOffersApiKeyField(host), isFalse, reason: host);
      expect(sourceOffersWebSession(host), isFalse, reason: host);
      expect(sourceHiddenWhenNsfwOff(host), isTrue, reason: host);
      expect(sourceCategoryForHost(host), SourceCategory.furry, reason: host);
    }
    // Bundled real icons, never the generic globe.
    expect(
      File('assets/icon/favicons/yiff-party.com.png').existsSync(),
      isTrue,
    );
    expect(
      File('assets/icon/favicons/lionwebsite.xyz.png').existsSync(),
      isTrue,
    );
  });

  test('§1280 LionWebsite hit: tags/artist mapped, tagless and '
      'shotacon dropped', () {
    final Post? post = parseLionWebsiteHit({
      'id': 3000370,
      'title': 'Wolf Comic',
      'kind': 'gallery',
      'tags': ['artist:kamyuel', 'character:judy hopps', 'male:furry'],
      'admin_tags': ['兽'],
      'cover_image': 'https://images.lionwebsite.xyz/c.avif',
      'timestamp': 1767000000,
      'reaction_positive_count': 12,
    });
    expect(post, isNotNull);
    expect(post!.uploaderName, 'kamyuel');
    expect(post.tags['artist'], ['kamyuel']);
    expect(post.allTags, contains('judy_hopps'));
    expect(post.rating, Rating.e);
    expect(
      parseLionWebsiteHit({
        'id': 1,
        'title': 'Tagless',
        'kind': 'gallery',
        'tags': <String>[],
      }),
      isNull,
    );
    expect(
      parseLionWebsiteHit({
        'id': 2,
        'title': 'Blocked',
        'kind': 'gallery',
        'tags': ['male:shotacon'],
      }),
      isNull,
    );
    expect(
      parseLionWebsiteHit({
        'id': 3,
        'title': 'Collection',
        'kind': 'collection',
        'tags': ['male:furry'],
      }),
      isNull,
    );
    expect(lionWebsiteTagIsProhibited('male:shotacon'), isTrue);
    expect(lionWebsiteTagIsProhibited('male:furry'), isFalse);
  });

  test('§1280 LionWebsite search body: HAR sorts and exact tags', () {
    final home = lionWebsiteSearchBody('', 2);
    expect(home.body['offset'], 20);
    expect(home.body['filter'], 'kind != "collection"');
    expect(home.body['sort'], ['updated_at_sort:desc', 'timestamp:desc']);
    final hot = lionWebsiteSearchBody('order:rank', 1);
    expect(hot.body['sort'], [
      'reaction_score:desc',
      'reaction_positive_count:desc',
      'timestamp:desc',
    ]);
    final tag = lionWebsiteSearchBody('artist:kamyuel', 1);
    expect(tag.exactTags, ['kamyuel']);
    expect(tag.body['q'], 'kamyuel');
  });

  test('§1280 LionWebsite token leg wired, never logged', () {
    final String src = File(
      'lib/post/data/lionwebsite.dart',
    ).readAsStringSync();
    expect(src, contains('/api/search_token'));
    expect(src, contains("'Authorization': 'Bearer \$bearer'"));
    expect(src, contains('e.statusCode != 401'));
    // The token value itself never reaches a log line.
    expect(src, isNot(contains('token=\$')));
    expect(src, isNot(contains('bearer=\$')));
  });

  test('§1280 Yiff Party cards: premium and prohibited dropped', () {
    const String body =
        '{"href":"/yiff/wolf-one/","className":"card-link",'
        '"aria-label":"Wolf One","children":[["\$","\$L1",null,'
        '{"postId":101,"isPremium":false,'
        '"realUrl":"https://cdn.yiff-party.com/a.webp"}]]}'
        '{"href":"/yiff/blur-one/","className":"card-link",'
        '"aria-label":"Blur","children":[["\$","\$L1",null,'
        '{"postId":102,"isPremium":true,'
        '"realUrl":"https://cdn.yiff-party.com/premium-blur.webp"}]]}'
        '{"href":"/yiff/cub-story/","className":"card-link",'
        '"aria-label":"Cub Story","children":[["\$","\$L1",null,'
        '{"postId":103,"isPremium":false,'
        '"realUrl":"https://cdn.yiff-party.com/b.webp"}]]}';
    final parsed = parseYiffPartyList(body);
    expect(parsed.cards.map((p) => p.id), [101]);
    expect(parsed.premium, 1);
    expect(parsed.cards.single.rating, Rating.e);
  });

  test('§1280 Yiff Party detail: categorized tags and artist', () {
    const String body =
        '{"post":{"id":101,"slug":"wolf-one","title":"Wolf One",'
        '"isPremium":false,"isAnimated":false,'
        '"featuredImage":"https://cdn.yiff-party.com/full.webp",'
        '"displayImage":"https://cdn.yiff-party.com/disp.webp",'
        '"thumbnailUrl":"https://cdn.yiff-party.com/thumb.webp",'
        '"imageWidth":1200,"imageHeight":900,"likeCount":7}}'
        '{"href":"/genre/dragonplayer/","prefetch":false,'
        '"title":"dragonplayer","className":"min-w-0 truncate '
        'hover:underline t-ar"}'
        '{"href":"/genre/judy-hopps/","prefetch":false,'
        '"title":"judy hopps","className":"min-w-0 truncate '
        'hover:underline t-ch"}'
        '{"href":"/genre/erection/","prefetch":false,'
        '"title":"erection","className":"min-w-0 truncate '
        'hover:underline t-ge"}';
    final Post post = parseYiffPartyDetail(body, 'wolf-one');
    expect(post.id, 101);
    expect(post.uploaderName, 'dragonplayer');
    expect(post.tags['artist'], ['dragonplayer']);
    expect(post.tags['character'], ['judy_hopps']);
    expect(post.allTags, contains('erection'));
    expect(post.score, 7);
    expect(yiffPartyTagIsProhibited('young_adult'), isTrue);
    expect(yiffPartyTagIsProhibited('erection'), isFalse);
  });

  test('§1280 Yiff Party routes and RSC fetch form', () {
    expect(yiffPartyListRoute('', 2).url, 'https://yiff-party.com/?page=2');
    expect(
      yiffPartyListRoute('judy_hopps', 1).url,
      'https://yiff-party.com/genre/judy-hopps/',
    );
    expect(
      yiffPartyListRoute('artist:dragonplayer', 3).url,
      'https://yiff-party.com/genre/dragonplayer/?page=3',
    );
    expect(
      yiffPartyListRoute('judy_hopps -zootopia', 1).url,
      contains('/search/?tags='),
    );
    final String src = File('lib/post/data/yiffparty.dart').readAsStringSync();
    expect(src, contains("'RSC': '1'"));
    expect(src, contains('_rsc'));
    // Guest upvote HAR form; no invented downvote/favourite.
    expect(src, contains('/api/posts/\$slug/react/'));
    expect(src, contains("'type': 'LIKE'"));
    expect(src, isNot(contains('DISLIKE')));
  });
}
