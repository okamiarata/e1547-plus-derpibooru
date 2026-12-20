import 'package:e1547/app/data/navigation.dart';
import 'package:e1547/shared/widget/navigation.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §723 (Okami 2026-12-19 20:01 CST, Twitch captures):
/// the Streaming side menu repeated sections — Home,
/// Categories, Search, Following and Profile ×3,
/// Subscriptions and My Categories ×2 — because the
/// §721 visibility ignored each section's family, so
/// the live/series/video copies all showed at once.
/// Every defined section must appear exactly once, in
/// the source's exact defined order, for every source.
StreamingSource src(
  StreamingSourceKind kind, {
  MultimediaSourceCategory? category,
}) => StreamingSource(
  name: kind.name,
  kind: kind,
  baseUrl: '',
  categoryOverride: category,
);

/// Labels the drawer would show for [source], in drawer
/// order: family sections filtered by the same
/// visibility the navigation layer uses, destinations
/// re-sorted by the active source's exact menu.
List<String> drawerLabels(StreamingSource source) {
  final String row = streamingActiveSourceRow(source);
  final active = streamingActiveSourceParse(row);
  final Set<String> visiblePaths = {
    for (final section in streamingDrawerSections())
      if (streamingDrawerSectionVisible(
        activeKind: active.kind,
        activeCategory: active.category,
        family: section.family,
        item: section.item,
      ))
        section.path,
  };
  final destinations = rootDestinationsWithCustomCategories(
    feedCategories: const [],
    creatorCategories: const [],
    activeStreamingSource: row,
  );
  return [
    for (final destination in destinations)
      if (visiblePaths.contains(destination.path))
        (destination as NamedRouterDrawerDestination).name,
  ];
}

List<String> menuLabels(StreamingSource source) => [
  for (final item in streamingMenuFor(source)) item.label,
];

void main() {
  group('§723 no repeated Streaming menu sections', () {
    final Map<String, StreamingSource> sources = {
      'Twitch (live)': src(StreamingSourceKind.twitch),
      'Kick (live)': src(StreamingSourceKind.kick),
      'Picarto (live)': src(StreamingSourceKind.picarto),
      'TikTok Live': src(
        StreamingSourceKind.tiktok,
        category: MultimediaSourceCategory.streaming,
      ),
      'Anikoto (anime)': src(StreamingSourceKind.anikoto),
      'AnimeOnsen (anime)': src(StreamingSourceKind.animeonsen),
      'AniPM (anime)': src(StreamingSourceKind.anipm),
      'HentaiLa (hentai)': src(StreamingSourceKind.hentaila),
      'Hanime (hentai)': src(StreamingSourceKind.hanime),
      'Hentai Haven (hentai)': src(StreamingSourceKind.hentaiHaven),
      'YouTube (video)': src(StreamingSourceKind.youtube),
      'TikTok Video': src(
        StreamingSourceKind.tiktok,
        category: MultimediaSourceCategory.video,
      ),
      'Bilibili (video)': src(StreamingSourceKind.bilibili),
      'Jellyfin (own server)': src(StreamingSourceKind.jellyfin),
    };
    for (final MapEntry<String, StreamingSource> entry in sources.entries) {
      test('${entry.key}: exact menu, once each, in order', () {
        final List<String> shown = drawerLabels(entry.value);
        expect(shown, menuLabels(entry.value), reason: entry.key);
        expect(
          shown.toSet().length,
          shown.length,
          reason: '${entry.key} repeats a section: $shown',
        );
        expect(shown, isNot(contains('Genres')), reason: entry.key);
      });
    }

    test('Twitch regression: the ×3 sections from the captures', () {
      final List<String> shown = drawerLabels(src(StreamingSourceKind.twitch));
      expect(shown, [
        'Home',
        'Categories',
        'Search',
        'Subscriptions',
        'Following',
        'Clips',
        'Bookmarks',
        'Profile',
      ]);
    });

    test('TikTok Live and Video never mix their menus', () {
      final List<String> live = drawerLabels(
        src(
          StreamingSourceKind.tiktok,
          category: MultimediaSourceCategory.streaming,
        ),
      );
      expect(live, containsAll(['Categories', 'Events']));
      // §749: My Categories is a top button in Categories.
      expect(live, isNot(contains('My Categories')));
      expect(live, isNot(contains('Hot')));
      expect(live, isNot(contains('Favourites')));
      final List<String> video = drawerLabels(
        src(
          StreamingSourceKind.tiktok,
          category: MultimediaSourceCategory.video,
        ),
      );
      expect(video, containsAll(['Hot', 'Favourites', 'Playlists']));
      expect(video, isNot(contains('My Categories')));
      expect(video, isNot(contains('Events')));
    });

    test('legacy active row (no category) still parses; TikTok = Live', () {
      final active = streamingActiveSourceParse('7|tiktok|TikTok Live');
      expect(active.kind, StreamingSourceKind.tiktok);
      expect(active.category, isNull);
      expect(
        menuLabels(
          src(
            StreamingSourceKind.tiktok,
            category: MultimediaSourceCategory.streaming,
          ),
        ),
        [
          for (final item in streamingActiveMenu(active.kind!, active.category))
            item.label,
        ],
      );
      final roundTrip = streamingActiveSourceParse(
        streamingActiveSourceRow(
          src(
            StreamingSourceKind.tiktok,
            category: MultimediaSourceCategory.video,
          ),
        ),
      );
      expect(roundTrip.category, MultimediaSourceCategory.video);
    });

    test('History only where the source has its own', () {
      expect(
        drawerLabels(src(StreamingSourceKind.anikoto)),
        contains('History'),
      );
      expect(
        drawerLabels(src(StreamingSourceKind.youtube)),
        contains('History'),
      );
      expect(
        drawerLabels(src(StreamingSourceKind.twitch)),
        isNot(contains('History')),
      );
      expect(
        drawerLabels(src(StreamingSourceKind.hanime)),
        isNot(contains('History')),
      );
    });
  });

  group('§723 sibling menus share no duplicate destinations', () {
    test('every drawer path is unique', () {
      final List<String?> paths = [
        for (final destination in rootDestintations) destination.path,
      ];
      expect(paths.toSet().length, paths.length);
    });

    test('Manga/Series sections once each, exact order', () {
      final List<String> manga = [
        for (final destination in rootDestintations)
          if (destination.path?.startsWith('/manga/') ?? false)
            (destination as NamedRouterDrawerDestination).name,
      ];
      expect(manga, [
        'Home',
        'Hot',
        'Random',
        'Categories',
        'Search',
        'Favourites',
        'Updates',
        'Status',
        'Subscriptions',
        'Bookmarks',
        'History',
        'My Pools',
        'Profile',
        'Timeline',
      ]);
      expect(manga.toSet().length, manga.length);
    });
  });
}
