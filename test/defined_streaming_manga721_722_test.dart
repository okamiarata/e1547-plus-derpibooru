import 'package:e1547/shared/data/mangadex.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

StreamingSource src(
  StreamingSourceKind kind, {
  MultimediaSourceCategory? category,
  String username = '',
}) => StreamingSource(
  name: kind.name,
  kind: kind,
  baseUrl: '',
  username: username,
  categoryOverride: category,
);

List<String> labels(StreamingSource source) => [
  for (final item in streamingMenuFor(source)) item.label,
];

void main() {
  group('§721 exact menus, no loose Genres', () {
    test('hentai menus', () {
      expect(labels(src(StreamingSourceKind.hentaila)), [
        'Home',
        'Hot',
        'Random',
        'Categories',
        'Search',
        'Subscriptions',
        'Status',
        // §781: local Playlist joins HentaiLa.
        'Playlist',
        'Bookmarks',
      ]);
      // §780/§781: Hanime gains local Status + Playlist.
      expect(labels(src(StreamingSourceKind.hanime)), [
        'Home',
        'Hot',
        'Random',
        'Categories',
        'Search',
        'Status',
        'Playlist',
        // §824: Bookmarks in every menu.
        'Bookmarks',
      ]);
      expect(labels(src(StreamingSourceKind.hentaiHaven)), [
        'Home',
        'Hot',
        'Random',
        'Categories',
        'Search',
        'R34',
        'Playlist',
        'Favourites',
        // §780: Hentai Haven gains local Status.
        'Status',
        'Bookmarks',
        'Profile',
      ]);
    });
    test('anime menus', () {
      expect(labels(src(StreamingSourceKind.anikoto)), contains('History'));
      expect(
        labels(src(StreamingSourceKind.anikoto)),
        isNot(contains('Favourites')),
      );
      expect(labels(src(StreamingSourceKind.animeonsen)), [
        'Home',
        'Categories',
        'Search',
        'Random',
        // §781: local Playlist joins AnimeOnsen.
        'Playlist',
        'Status',
        'Bookmarks',
        'Profile',
      ]);
      expect(labels(src(StreamingSourceKind.anipm)), contains('History'));
      expect(
        labels(src(StreamingSourceKind.anipm)),
        isNot(contains('Following')),
      );
    });
    test('video and live menus, TikTok split', () {
      expect(labels(src(StreamingSourceKind.youtube)), [
        'Home',
        'Search',
        'Subscriptions',
        'Following',
        'Favourites',
        'Watch Later',
        'Playlists',
        'History',
        'Bookmarks',
        'Profile',
      ]);
      final video = src(
        StreamingSourceKind.tiktok,
        category: MultimediaSourceCategory.video,
      );
      final live = src(
        StreamingSourceKind.tiktok,
        category: MultimediaSourceCategory.streaming,
      );
      expect(labels(video), contains('Hot'));
      expect(labels(live), contains('Events'));
      expect(labels(live), isNot(contains('Clips')));
      expect(labels(src(StreamingSourceKind.bilibili)), contains('Hot'));
      expect(labels(src(StreamingSourceKind.picarto)), isNot(contains('Hot')));
      expect(labels(src(StreamingSourceKind.twitch)), contains('Clips'));
      expect(labels(src(StreamingSourceKind.kick)), contains('Events'));
    });
    test('no defined menu has Genres or Recommended faked', () {
      for (final kind in const [
        StreamingSourceKind.hentaila,
        StreamingSourceKind.hanime,
        StreamingSourceKind.hentaiHaven,
        StreamingSourceKind.anikoto,
        StreamingSourceKind.animeonsen,
        StreamingSourceKind.anipm,
        StreamingSourceKind.youtube,
        StreamingSourceKind.bilibili,
        StreamingSourceKind.twitch,
        StreamingSourceKind.kick,
      ]) {
        expect(labels(src(kind)), isNot(contains('Genres')), reason: '$kind');
        expect(
          labels(src(kind)),
          isNot(contains('Recommended')),
          reason: '$kind',
        );
      }
    });
  });

  group('§721 defined routes', () {
    test('section urls', () {
      expect(
        streamingDefinedSectionUrl(
          src(StreamingSourceKind.hentaila),
          StreamingBrowseMode.popular,
        ),
        'https://hentaila.com/catalogo?order=score',
      );
      expect(
        streamingDefinedSectionUrl(
          src(StreamingSourceKind.anikoto),
          StreamingBrowseMode.newStreams,
        ),
        'https://anikoto.cz/latest-updated',
      );
      expect(
        streamingDefinedSectionUrl(
          src(StreamingSourceKind.youtube),
          StreamingBrowseMode.watchLater,
        ),
        'https://m.youtube.com/playlist?list=WL',
      );
      expect(
        streamingDefinedSectionUrl(
          src(StreamingSourceKind.twitch),
          StreamingBrowseMode.newStreams,
        ),
        'https://www.twitch.tv/directory/all',
      );
      expect(
        streamingDefinedSectionUrl(
          src(StreamingSourceKind.kick),
          StreamingBrowseMode.newStreams,
        ),
        'https://kick.com/browse',
      );
    });
    test('search urls and filters', () {
      expect(
        streamingDefinedSearchUrl(
          src(StreamingSourceKind.youtube),
          'shorts:furry',
        ),
        contains('sp=EgIQCQ'),
      );
      expect(
        streamingDefinedSearchUrl(src(StreamingSourceKind.tiktok), 'live:art'),
        'https://www.tiktok.com/search/live?q=art',
      );
      expect(
        streamingDefinedSearchUrl(src(StreamingSourceKind.bilibili), 'furry'),
        'https://search.bilibili.com/all?keyword=furry',
      );
      expect(
        streamingDefinedSearchUrl(
          src(StreamingSourceKind.animeonsen),
          'Beastars',
        ),
        'https://www.animeonsen.xyz/search/Beastars',
      );
      expect(
        streamingDefinedSearchUrl(
          src(StreamingSourceKind.anipm),
          'describe:wolf',
        ),
        'https://anipm.pk/search?mode=describe&w=wolf',
      );
    });
    test('categories: bilibili 29, adult genres gated', () {
      expect(
        streamingDefinedCategories(src(StreamingSourceKind.bilibili)),
        hasLength(29),
      );
      final gated = streamingDefinedCategories(
        src(StreamingSourceKind.anikoto),
      );
      expect(gated.map((e) => e.title), isNot(contains('Hentai')));
      final open = streamingDefinedCategories(
        src(StreamingSourceKind.anikoto),
        nsfwAllowed: true,
      );
      expect(open.map((e) => e.title), contains('Hentai'));
      expect(open, hasLength(54));
      expect(
        streamingDefinedCategories(
          src(StreamingSourceKind.animeonsen),
          nsfwAllowed: true,
        ),
        hasLength(66),
      );
    });
    test('presets: TikTok Live and Bilibili in Streaming', () {
      expect(
        streamingPresets.any(
          (p) =>
              p.name == 'TikTok Live' &&
              p.category == MultimediaSourceCategory.streaming,
        ),
        isTrue,
      );
      expect(
        streamingPresets.any(
          (p) =>
              p.kind == StreamingSourceKind.bilibili &&
              p.category == MultimediaSourceCategory.streaming,
        ),
        isTrue,
      );
    });
  });

  group('§722 manga defined links', () {
    test('mangadex tabs, history, search', () {
      expect(
        mangaDexDefinedLinkPath(
          'https://mangadex.org/titles/follows?tab=plan-to-read',
        ),
        '/manga/status?status=Plan+to+read',
      );
      expect(
        mangaDexDefinedLinkPath('https://mangadex.org/my/history'),
        '/manga/history',
      );
      expect(
        mangaDexDefinedLinkPath('https://mangadex.org/search?q=Furry'),
        '/manga/search?q=Furry',
      );
    });
    test('toonkotsu random, collections, history, search', () {
      expect(
        toonkotsuDefinedLinkPath('https://toonkotsu.com/random'),
        '/manga/random',
      );
      expect(
        toonkotsuDefinedLinkPath('https://toonkotsu.com/collections'),
        '/manga/collections',
      );
      expect(
        toonkotsuDefinedLinkPath('https://toonkotsu.com/history'),
        '/manga/history',
      );
      expect(
        toonkotsuDefinedLinkPath('https://toonkotsu.com/browse?q=Beastars'),
        '/manga/search?q=Beastars',
      );
    });
  });
}
