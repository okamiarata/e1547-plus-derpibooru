import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§994 preset Manga-only, NSFW, guest+web session, no API key', () {
    const String host = 'https://nhentai.net';
    expect(sourcePresetForHost(host)?.name, 'nhentai');
    expect(isNhentaiHost(host), isTrue);
    expect(isMangaSeriesSource(host), isTrue);
    expect(isCommunityGallerySource(host), isFalse);
    expect(isNsfwClassifiedSourceHost(host), isTrue);
    expect(sourceGuestAllowed(host), isTrue);
    expect(sourceWebsiteSessionOnly(host), isTrue);
    expect(sourceOffersApiKeyField(host), isFalse);
    expect(isKnownNonBooruHost(host), isTrue);
    // §1014 HAR: heart + Favourites wired; still no
    // Profile / no Submit.
    expect(supportsPostFavorite(host), isTrue);
    expect(sourceHasFavouritesSection(host), isTrue);
    expect(sourceHasProfileSection(host), isFalse);
    expect(sourceHasAudioVideoContent(host), isFalse);
  });

  test('§994 list parser: cards, prohibited tag ids and titles out', () {
    final List<Post> posts = parseNhentaiList({
      'result': [
        {
          'id': 100,
          'english_title': 'Wolf Tales [English]',
          'thumbnail': 'galleries/1/thumb.webp',
          'thumbnail_width': 250,
          'thumbnail_height': 350,
          'num_favorites': 42,
          'tag_ids': [7546],
        },
        {
          'id': 101,
          'english_title': 'Blocked by tag id',
          'thumbnail': 'galleries/2/thumb.webp',
          'tag_ids': [19440],
        },
        {
          'id': 102,
          'english_title': 'lolicon tales',
          'thumbnail': 'galleries/3/thumb.webp',
          'tag_ids': <int>[],
        },
      ],
    });
    expect(posts, hasLength(1));
    expect(posts.single.id, 100);
    expect(posts.single.rating, Rating.e);
    expect(
      posts.single.preview,
      'https://t.nhentai.net/galleries/1/thumb.webp',
    );
    expect(posts.single.pools, [100]);
    expect(posts.single.favCount, 42);
  });

  test('§994 detail parser: tags by type, artist, pages as children', () {
    final detail = parseNhentaiDetail({
      'id': 100,
      'title': {'english': 'Wolf Tales [English]'},
      'cover': {'path': 'galleries/1/cover.webp', 'width': 350, 'height': 490},
      'thumbnail': {'path': 'galleries/1/thumb.webp'},
      'upload_date': 1700000000,
      'num_favorites': 7,
      'tags': [
        {'type': 'artist', 'name': 'mr e'},
        {'type': 'parody', 'name': 'wolf series'},
        {'type': 'tag', 'name': 'furry'},
        {'type': 'language', 'name': 'english'},
        {'type': 'category', 'name': 'doujinshi'},
      ],
      'pages': [
        {
          'number': 1,
          'path': 'galleries/1/1.webp',
          'thumbnail': 'galleries/1/1t.webp',
          'width': 1200,
          'height': 1700,
        },
        {
          'number': 2,
          'path': 'galleries/1/2.webp',
          'thumbnail': 'galleries/1/2t.webp',
        },
      ],
    });
    expect(detail.pages, hasLength(2));
    expect(detail.pages.first.file, 'https://i.nhentai.net/galleries/1/1.webp');
    expect(detail.post.allTags, containsAll(['furry', 'mr_e', 'wolf_series']));
    expect(detail.post.uploaderName, 'mr e');
    expect(detail.post.relationships.children, [
      for (final Post p in detail.pages) p.id,
    ]);
    expect(nhentaiGalleryIdForPage(detail.pages.first.id), 100);
  });

  test('§994 routes: home, hot, search distinct, exclusions always', () {
    final home = nhentaiListRoute('', 2)!;
    expect(home.path, '/api/v2/galleries');
    expect(home.query['page'], 2);
    final hot = nhentaiListRoute('order:score', 1)!;
    expect(hot.path, '/api/v2/search');
    expect(hot.query['sort'], 'popular');
    expect(hot.query['query'], contains('-lolicon'));
    final search = nhentaiListRoute('tag:furry language:english', 3)!;
    // §1013: applied form is tag:"furry" (Okami example).
    expect(search.query['query'], contains('tag:"furry"'));
    expect(search.query['query'], contains('-shotacon'));
    expect(search.query['page'], 3);
    // Prohibited category never navigable.
    expect(nhentaiListRoute('tag:lolicon', 1), isNull);
    expect(nhentaiListRoute('shotacon', 1), isNull);
    // Categories never list prohibited tags.
    expect(
      nhentaiCategories.any(
        (c) => c.query.contains('lolicon') || c.query.contains('shotacon'),
      ),
      isFalse,
    );
  });
}
