import 'package:dio/dio.dart';
import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/new_tab.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/upload/upload.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';

// §325 Gallery drawer sections, separated only by the light
// gray divider line — no section names are shown.
const String _drawerDiscoveryGroup = 'gallery-discovery';
const String _drawerAccountGroup = 'gallery-account';
const String _drawerLocalGroup = 'gallery-local';
const String _drawerForumGroup = 'gallery-forum';
const String _drawerFollowsGroup = 'follows';
// §326 Creator drawer sections, separated only by the light
// gray divider line — no section names are shown. Home,
// Search and Timeline are shared with the other modes, so
// their group is resolved per mode (creator-top in Creator,
// discovery/local in Gallery §325).
const String _drawerCreatorTopGroup = 'creator-top';
const String _drawerCreatorWorkflowGroup = 'creator-workflow';
const String _drawerCreatorToolsGroup = 'creator-tools';
const String _drawerCreatorWorksGroup = 'creator-works';
const String _drawerCreatorShopGroup = 'creator-shop';
const String _drawerCharactersGroup = 'characters';
const String _drawerFeedsGroup = 'feeds';
const String _drawerMultimediaGroup = 'multimedia';
const String _drawerMultimediaMarksGroup = 'multimedia-marks';
const String _drawerStreamingGroup = 'streaming';
const String _drawerStreamingMarksGroup = 'streaming-marks';
const String _drawerSettingsGroup = 'settings';

/// The drawer mode the [RouterDrawer] menu is currently showing.
/// Read through `visible` callbacks so the menu rebuilds when the
/// mode changes (the switcher also calls
/// `RouterDrawerController.refresh()`).
DrawerMode _drawerMode(BuildContext context) =>
    // §393: inside a split panel the panel's own mode wins;
    // outside, the global setting as before.
    DrawerModeScope.maybeOf(context)?.mode ??
    context.watch<Settings>().drawerMode.value;

bool _visibleInViewer(BuildContext context) =>
    _drawerMode(context) == DrawerMode.viewer;

bool _visibleInGalleryVariant(BuildContext context) =>
    _drawerMode(context).isGalleryVariant;

bool _visibleInCreator(BuildContext context) =>
    _drawerMode(context) == DrawerMode.creator;

bool _visibleInCharacters(BuildContext context) =>
    _drawerMode(context) == DrawerMode.characters;

bool _visibleInFeeds(BuildContext context) =>
    _drawerMode(context) == DrawerMode.feeds;

bool _visibleInMultimedia(BuildContext context) =>
    _drawerMode(context) == DrawerMode.multimedia;

bool _visibleInStreaming(BuildContext context) =>
    _drawerMode(context) == DrawerMode.streaming;

bool _visibleInManga(BuildContext context) =>
    _drawerMode(context) == DrawerMode.manga;

/// §1454/§1455: Manga/Series with a solo-pools dual
/// source active (e621, Derpibooru, FurAffinity,
/// Tailspace and every Gallery source with pools
/// wired, real or synthetic): Home appears like a
/// manga source Home but shows only pools, the side
/// menu reduces to Home + My Pools + Bookmarks +
/// Subscriptions and landing routes open Pools, never
/// the Gallery feed or Home posts. In Gallery the
/// same identity stays complete.
bool _mangaPoolsOnly(BuildContext context) {
  if (!_visibleInManga(context)) return false;
  final Identity identity = context.watch<IdentityClient>().identity;
  return isPoolsOnlyDualSource(identity.host, headers: identity.headers);
}

bool _visibleInMangaFull(BuildContext context) =>
    _visibleInManga(context) && !_mangaPoolsOnly(context);

/// §710: kind of the last opened Streaming source;
/// its family shapes the side menu sections.
StreamingSourceKind? _activeStreamingKind(BuildContext context) =>
    streamingActiveSourceParse(
      context.watch<Settings>().activeStreamingSource.value,
    ).kind;

bool _streamingHasActiveSource(BuildContext context) =>
    _activeStreamingKind(context) != null;

/// §710: one §708 section in the side menu, visible
/// only in Streaming mode while the active source's
/// own menu carries it (Haven R34 only on Haven).
/// §723: the section's family must be the active
/// source's family too — ignoring it showed the
/// live/series/video copies of Home, Categories,
/// Search, Following and Profile all at once
/// (Okami 2026-12-19 20:01 CST, Twitch captures).
bool _visibleStreamingSection(
  BuildContext context,
  StreamingMenuFamily family,
  StreamingMenuItem item,
) {
  if (!_visibleInStreaming(context)) return false;
  final active = streamingActiveSourceParse(
    context.watch<Settings>().activeStreamingSource.value,
  );
  return streamingDrawerSectionVisible(
    activeKind: active.kind,
    activeCategory: active.category,
    activeVariant: active.variant,
    family: family,
    item: item,
  );
}

/// §326: Home and Search open the Creator drawer together
/// with Timeline; in Gallery they stay in the discovery
/// section (§325).
String _topGroup(BuildContext context) =>
    _drawerMode(context) == DrawerMode.creator
    ? _drawerCreatorTopGroup
    : _drawerDiscoveryGroup;

/// §326: Timeline closes the Creator top section; in
/// Gallery it stays in the local section (§325).
String _timelineGroup(BuildContext context) =>
    _drawerMode(context) == DrawerMode.creator
    ? _drawerCreatorTopGroup
    : _drawerLocalGroup;

/// §325: the account section (Profile, Favourites, Follows,
/// Post Updates, Comic Updates) only shows with a signed-in
/// identity on the active source; guests hide it completely.
bool _signedIn(BuildContext context) {
  final String? username = context.watch<IdentityClient>().identity.username;
  return username != null && username.isNotEmpty;
}

bool _visibleAccount(BuildContext context) =>
    _visibleInGalleryVariant(context) &&
    _signedIn(context) &&
    // §1454: no Post Updates/Follows/Comic Updates
    // leak into a solo-pools Manga menu.
    !_mangaPoolsOnly(context);

/// §324/§325: Follows/Post Updates/Comic Updates only where
/// the original source lets you follow artist profiles.
bool _visibleFollowedAccount(BuildContext context) {
  if (!_visibleAccount(context)) return false;
  final String host = context.watch<IdentityClient>().identity.host;
  if (!sourceHasPostUpdatesSection(host)) return false;
  if (isPixivR18Host(host)) {
    return !context.watch<Settings>().hideNsfwPublished.value;
  }
  return true;
}

/// §355: Follows list visibility (Dev Tools: only with
/// an assigned follows endpoint).
bool _visibleFollowsAccount(BuildContext context) {
  if (!_visibleAccount(context)) return false;
  final String host = context.watch<IdentityClient>().identity.host;
  if (!sourceHasFollowsSection(host)) return false;
  if (isPixivR18Host(host)) {
    return !context.watch<Settings>().hideNsfwPublished.value;
  }
  return true;
}

/// The Timeline is per-mode (task 12): viewer keeps its
/// followed posts, creator shows the studio activity history
/// with due task reminders (dedicated build 4), characters
/// shows the Characters/Stories change log, and feeds has its
/// own Timeline entry below New Submissions
/// (`/feeds/timeline`, every source's subscriptions as text).
/// §270: who Profile opens for. A Dev Tools JSON gallery
/// is guest-only, but its spec can declare which artist in
/// the JSON is the owner; Profile then belongs to that
/// artist (only their content) even without a username.
String? _profileName(BuildContext context) {
  final Identity identity = context.watch<IdentityClient>().identity;
  final String owner =
      JsonGallerySpecs.instance.forHost(identity.host)?.profileArtist ?? '';
  if (owner.isNotEmpty) return owner;
  return identity.username;
}

bool _visibleInViewerCreatorOrCharacters(BuildContext context) {
  final DrawerMode mode = _drawerMode(context);
  return mode == DrawerMode.viewer ||
      mode == DrawerMode.creator ||
      mode == DrawerMode.characters;
}

final List<RouterDrawerDestination> rootDestintations = _orderedDestinations([
  // §1080: browser-style new tab page. Hidden from
  // every menu (the + button opens it in a workspace
  // tab); the route exists so the primary Navigator
  // and a detached window can reach it too. §1081:
  // the page itself refuses on a phone / wherever
  // the tabs/windows system is off. Its group
  // is its own, never the general/settings group it
  // grids, so it never lists itself.
  NamedRouterDrawerDestination(
    path: '/new-tab',
    name: 'New tab',
    icon: const Icon(Icons.tab_outlined),
    builder: (context) => const NewTabPage(),
    unique: true,
    group: 'new-tab',
    visible: (context) => false,
  ),
  NamedRouterDrawerDestination(
    path: '/',
    name: 'Home',
    icon: const Icon(Icons.home),
    // Home is per-mode, like /tasks and /history below: the viewer
    // home is the source feed, the creator home is a local feed of
    // the studio, the characters home is a summary of the gallery,
    // and the feeds home is the aggregated items of the subscribed
    // feeds (read-only — managing lives on the Feeds page). The
    // branch is decided when the route opens — switching modes
    // while on the page keeps the old page until navigating away
    // and back.
    builder: (context) => switch (_drawerMode(context)) {
      DrawerMode.viewer => const HomePage(),
      DrawerMode.manga =>
        _mangaPoolsOnly(context) ? const PoolsPage() : const HomePage(),
      DrawerMode.creator => const CreatorHomePage(),
      DrawerMode.characters => const CharactersHomePage(),
      DrawerMode.feeds => const FeedsPage(manage: false),
      // §383: Multimedia Home shows the recent items of
      // every section, titled with the mode name + Home.
      DrawerMode.multimedia => MultimediaHomePage(
        onOpenNewSubmissions: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                const NewSubmissionsPage(multimediaNewSubmissions: true),
          ),
        ),
        onOpenTimeline: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const NewSubmissionsPage(multimediaTimeline: true),
          ),
        ),
        onOpenGalleryFavourites: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                const NewSubmissionsPage(multimediaFavourites: true),
          ),
        ),
      ),
      // §724: Streaming is a full mode like
      // Gallery/Manga, with no Personal source —
      // entering it opens the Home of the last
      // selected Streaming source (honest empty state
      // with Add/Manage when none is added).
      DrawerMode.streaming => const StreamingSectionPage(
        mode: StreamingBrowseMode.newStreams,
      ),
    },
    unique: true,
    group: _drawerDiscoveryGroup,
    groupBuilder: _topGroup,
    // §710: Manga/Series and an active Streaming
    // source carry their own Home in the side menu.
    visible: (context) =>
        !_visibleInManga(context) &&
        !(_visibleInStreaming(context) && _streamingHasActiveSource(context)),
  ),
  NamedRouterDrawerDestination(
    path: '/hot',
    name: 'Hot',
    icon: const Icon(Icons.whatshot),
    builder: (context) => const HotPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInViewer,
  ),
  // §321/§324 Followed: newest works from artists followed
  // on the source itself, only where the original site has
  // artist profiles with real follow/watch (see
  // followedSectionForHost). Tag boards (e621, Derpibooru,
  // Danbooru, Rule34) and E-Hentai watched tags never get
  // Followed. Sources whose follow exists but whose listing
  // still needs a HAR show the section with an honest
  // pending state. Distinct from New Submissions/Timeline
  // (local Subscribe). Order: Home, Hot, Followed, New,
  // Search, Profile.
  NamedRouterDrawerDestination(
    path: '/newest-followed',
    name: 'Post Updates',
    icon: const Icon(Icons.dynamic_feed),
    builder: (context) {
      final identity = context.watch<IdentityClient>().identity;
      final FollowedSection section = followedSectionForHost(identity.host);
      if (section.kind == FollowedSectionKind.pendingHar) {
        return _FollowedPendingPage(
          sourceName: section.sourceName,
          title: context.tr('Post Updates'),
        );
      }
      if (isFurAffinityHost(identity.host)) {
        return const FollowsTimelinePage();
      }
      if (isBlueskyHost(identity.host) && identity.username == null) {
        return _FollowedPendingPage(
          sourceName: 'Bluesky',
          signInOnly: true,
          title: context.tr('Post Updates'),
        );
      }
      return PostsPage(params: PostParams(tags: section.tags ?? ''));
    },
    unique: true,
    group: _drawerAccountGroup,
    visible: _visibleFollowedAccount,
  ),
  // §325 Follows: the artists followed on the source
  // itself, like FANBOX Follows — avatar + big name, tap
  // opens the profile. Only account section + artist-follow
  // sources (§324); listing verified for Bluesky, honest
  // pending-HAR state elsewhere until captured.
  NamedRouterDrawerDestination(
    path: '/follows',
    name: 'Follows',
    icon: const Icon(Icons.people),
    builder: (context) {
      final identity = context.watch<IdentityClient>().identity;
      if (isBlueskyHost(identity.host) && identity.username != null) {
        return _BlueskyFollowsPage(handle: identity.username!);
      }
      if (isFurAffinityHost(identity.host)) {
        return const _FurAffinityFollowsPage();
      }
      if (isWeasylHost(identity.host)) {
        return const _WeasylFollowsPage();
      }
      if (isPixivHost(identity.host)) {
        return const _PixivFollowsPage();
      }
      if (isItakuHost(identity.host)) {
        return const _ItakuFollowsPage();
      }
      if (isInkbunnyHost(identity.host)) {
        return const _InkbunnyFollowsPage();
      }
      if (isTailspaceHost(identity.host)) {
        return const _TailspaceFollowsPage();
      }
      if (isBoothHost(identity.host)) {
        return const _BoothFollowsPage();
      }
      if (isItchHost(identity.host)) {
        return const _ItchFollowsPage();
      }
      if (isSoFurryHost(identity.host)) {
        return const _SoFurryFollowsPage();
      }
      if (isWildDreamHost(identity.host)) {
        return const _WildDreamFollowsPage();
      }
      if (isPawchiveHost(identity.host)) {
        return const PawchiveArtistsPage(favoritesOnly: true);
      }
      if (jsonGallerySpecForHost(identity.host)?.hasFollows ?? false) {
        return const _JsonGalleryFollowsPage();
      }
      return _FollowedPendingPage(
        sourceName: followedSectionForHost(identity.host).sourceName,
        title: context.tr('Follows'),
        artistsList: true,
      );
    },
    unique: true,
    group: _drawerAccountGroup,
    visible: _visibleFollowsAccount,
  ),
  // §325 Comic Updates: pools/parents with new pages from
  // followed artists, Pools/Parents segmented (§314 split).
  NamedRouterDrawerDestination(
    path: '/comic-updates',
    name: 'Comic Updates',
    icon: const Icon(Icons.auto_stories),
    builder: (context) {
      final identity = context.watch<IdentityClient>().identity;
      final FollowedSection section = followedSectionForHost(identity.host);
      if (section.kind == FollowedSectionKind.pendingHar) {
        return _FollowedPendingPage(
          sourceName: section.sourceName,
          title: context.tr('Comic Updates'),
        );
      }
      return FollowedComicUpdatesPage(tags: section.tags ?? '');
    },
    unique: true,
    group: _drawerAccountGroup,
    visible: _visibleFollowedAccount,
  ),
  // Mobile R-18 tabs beside Popular (the R-18 source's
  // Hot): R-18 New / Following / Rankings (Okami
  // 2026-12-10, phone-browser view; the page 404s on
  // desktop). Rankings reuses the daily R-18 ranking
  // contract; New/Following surface an honest mobile-HAR
  // error until captured.
  for (final (String, String, IconData, String) tab in [
    ('/r18-new', 'R-18 New', Icons.fiber_new, 'pixiv:r18-new'),
    ('/r18-following', 'Following', Icons.people, 'pixiv:r18-following'),
    ('/r18-rankings', 'Rankings', Icons.leaderboard, 'pixiv:r18-rankings'),
  ])
    NamedRouterDrawerDestination(
      path: tab.$1,
      name: tab.$2,
      icon: Icon(tab.$3),
      builder: (context) => PostsPage(params: PostParams(tags: tab.$4)),
      unique: true,
      group: _drawerDiscoveryGroup,
      visible: (context) =>
          _visibleInViewer(context) &&
          isPixivR18Host(context.watch<IdentityClient>().identity.host) &&
          !context.watch<Settings>().hideNsfwPublished.value,
    ),
  // Pixiv "New" (/new_illust.php, HAR 2026-12-10):
  // everyone's newest works. Distinct from Followed below,
  // and from Home (Discovery). In the R-18 source it reads
  // the r18=true variant.
  NamedRouterDrawerDestination(
    path: '/newest-by-users',
    name: 'New',
    icon: const Icon(Icons.fiber_new),
    builder: (context) =>
        const PostsPage(params: PostParams(tags: 'pixiv:newest-by-users')),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: (context) =>
        _visibleInViewer(context) &&
        isPixivHost(context.watch<IdentityClient>().identity.host) &&
        (!isPixivR18Host(context.watch<IdentityClient>().identity.host) ||
            !context.watch<Settings>().hideNsfwPublished.value),
  ),
  NamedRouterDrawerDestination(
    path: '/search',
    name: 'Search',
    icon: const Icon(Icons.search),
    // Search is per-mode, like Home above: the viewer search
    // queries the source, the creator search only searches the
    // local studio (works, references, notes), the characters
    // search only searches characters, and the feeds search
    // searches within the subscribed feeds, the wikis and the
    // fanfics (three tabs — see FeedsSearchPage). Same
    // branch-on-open caveat as
    // Home.
    builder: (context) => switch (_drawerMode(context)) {
      DrawerMode.viewer => const PostsPage(),
      DrawerMode.manga =>
        _mangaPoolsOnly(context) ? const PoolsPage() : const PostsPage(),
      DrawerMode.creator => const CreatorSearchPage(),
      DrawerMode.characters => const CharactersSearchPage(),
      DrawerMode.feeds => const FeedsSearchPage(),
      DrawerMode.multimedia => PlaylistPage(
        title: context.tr('Music'),
        initialSection: PlaylistSection.audio,
      ),
      // §724: no Personal folder in Streaming; Search
      // is the last selected source's own search.
      DrawerMode.streaming => const StreamingSectionPage(
        mode: StreamingBrowseMode.newStreams,
        searchOpen: true,
      ),
    },
    group: _drawerDiscoveryGroup,
    groupBuilder: _topGroup,
    visible: (context) =>
        !_visibleInManga(context) &&
        !(_visibleInStreaming(context) && _streamingHasActiveSource(context)),
  ),
  NamedRouterDrawerDestination(
    path: '/yerf/artists',
    name: 'Artists',
    icon: const Icon(Icons.people),
    // The Yerf artist index: a people list, like Contacts —
    // circle avatar + name, no thumbnails. Visible only in
    // viewer mode while the active identity is Yerf.
    builder: (context) => const YerfArtistsPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: (context) =>
        _visibleInViewer(context) &&
        isYerfHost(context.watch<IdentityClient>().identity.host),
  ),
  // §871 Pawchive Artists, like Yerf's: its own
  // creators section + creator search + creator
  // favourite. Visible only in viewer mode while the
  // active identity is Pawchive.
  NamedRouterDrawerDestination(
    path: '/pawchive/artists',
    name: 'Artists',
    icon: const Icon(Icons.people),
    builder: (context) => const PawchiveArtistsPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: (context) =>
        _visibleInViewer(context) &&
        isPawchiveHost(context.watch<IdentityClient>().identity.host),
  ),
  // §1256 Itaku Artists, like Pawchive's: its own
  // artist search (/home/users on the site),
  // contacts rows. Visible only in viewer mode
  // while the active identity is Itaku.
  NamedRouterDrawerDestination(
    path: '/itaku/artists',
    name: 'Artists',
    icon: const Icon(Icons.people),
    builder: (context) => const ItakuArtistsPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: (context) =>
        _visibleInViewer(context) &&
        isItakuHost(context.watch<IdentityClient>().identity.host),
  ),
  NamedRouterDrawerDestination(
    path: '/profile',
    name: 'Profile',
    icon: const Icon(Icons.person),
    // Same page the drawer header avatar opens
    // (CurrentIdentityTile): the current user's profile. Hidden
    // for guests, exactly like the avatar tap is disabled without
    // a username (round 24, Okami's request) — except a JSON
    // gallery spec that declares its owner artist (§270).
    builder: (context) => UserLoadingPage.name(_profileName(context)!),
    unique: true,
    group: _drawerAccountGroup,
    visible: (context) =>
        _visibleInViewer(context) &&
        sourceHasProfileSection(
          context.watch<IdentityClient>().identity.host,
          headers: context.watch<IdentityClient>().identity.headers,
        ) &&
        _profileName(context) != null &&
        (_signedIn(context) ||
            (JsonGallerySpecs.instance
                        .forHost(context.watch<IdentityClient>().identity.host)
                        ?.profileArtist ??
                    '')
                .isNotEmpty),
  ),
  NamedRouterDrawerDestination(
    path: '/favorites',
    name: 'Favourites',
    icon: const Icon(Icons.favorite),
    // §720: ToonKotsu Favourites are its Library Liked.
    builder: (context) =>
        isToonkotsuHost(context.read<IdentityClient>().identity.host)
        ? const MangaStatusPage(
            initialToonkotsuStatus: ToonkotsuLibraryStatus.liked,
            title: 'Favourites',
          )
        : const FavPage(),
    unique: true,
    group: _drawerAccountGroup,
    // §354: a Dev Tools source shows Favourites only
    // when it declared a favourites or like endpoint.
    visible: (context) {
      final Identity identity = context.watch<IdentityClient>().identity;
      // §703: Kurosearch favourites are local, so the
      // entry shows even before the ID/API pair is saved
      // (no username on the identity yet).
      if (!_visibleInViewer(context) ||
          (!_visibleAccount(context) &&
              !isRule34Host(identity.host) &&
              // §720: ToonKotsu Liked is local, guest too.
              !isToonkotsuHost(identity.host))) {
        return false;
      }
      return sourceHasFavouritesSection(
        identity.host,
        headers: identity.headers,
      );
    },
  ),
  NamedRouterDrawerDestination(
    path: '/gallery/new-submissions',
    name: 'New Submissions',
    icon: const Icon(Icons.fiber_new),
    // Gallery New Submissions (task 12): the active source's
    // subscribed tags only — the Feeds one below aggregates
    // every source. Same page, narrowed scope.
    builder: (context) => const NewSubmissionsPage(activeSourceOnly: true),
    unique: true,
    group: _drawerLocalGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/gallery/new-comics',
    name: 'New Comics',
    icon: const Icon(Icons.auto_stories),
    // §228: Gallery New Comics below Gallery New
    // Submissions — only the selected source's subscribed
    // pools/comics; the Feeds one aggregates every source.
    builder: (context) => const NewComicsPage(activeSourceOnly: true),
    unique: true,
    group: _drawerLocalGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/timeline',
    name: 'Timeline',
    icon: const Icon(Icons.feed),
    builder: (context) => switch (_drawerMode(context)) {
      DrawerMode.creator => const CreatorTimelinePage(),
      DrawerMode.characters => const CharactersTimelinePage(),
      _ => const FollowsTimelinePage(),
    },
    unique: true,
    group: _drawerLocalGroup,
    groupBuilder: _timelineGroup,
    visible: _visibleInViewerCreatorOrCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/gallery/comics-timeline',
    name: 'Comics Timeline',
    icon: const Icon(Icons.auto_stories),
    // §314: Gallery Comics Timeline right below Gallery
    // Timeline, like Feeds — Pools/Parents segmented, active
    // source only, grid. Gallery Timeline itself is normal
    // subscription posts only (no mixed Pools button).
    builder: (context) => const ComicsTimelinePage(activeSourceOnly: true),
    unique: true,
    group: _drawerLocalGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/new-submissions',
    name: 'New Submissions',
    icon: const Icon(Icons.fiber_new),
    // Feeds New Submissions (dedicated build 3, Part 3): the
    // new images of all subscribed tags on all gallery
    // sources, in a grid. The Gallery variant above narrows
    // to the active source only (task 12).
    builder: (context) => const NewSubmissionsPage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/new-comics',
    name: 'New Comics',
    icon: const Icon(Icons.auto_stories),
    builder: (context) => const NewComicsPage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/timeline',
    name: 'Timeline',
    icon: const Icon(Icons.feed),
    // Feeds Timeline (task 12), below New Submissions: every
    // source's subscriptions as a text stream (text posts
    // included), source icon + name in dark gray above each
    // post, Manage Subscriptions on top.
    builder: (context) => const FeedsTimelinePage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/comics-timeline',
    name: 'Comics Timeline',
    icon: const Icon(Icons.auto_stories),
    // §230/§234: pools of the subscribed comics, in Feeds
    // with the timelines, before Gallery Favourites &
    // Bookmarks (§327).
    builder: (context) => const ComicsTimelinePage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/gallery-favourites',
    name: 'Gallery Favourites & Bookmarks',
    icon: const Icon(Icons.favorite),
    // §227/§234: after the timelines, before FANBOX —
    // every liked post of every
    // Gallery source in one grid (same page as New
    // Submissions, favourites scope).
    builder: (context) => const NewSubmissionsPage(favourites: true),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/fanbox',
    name: 'FANBOX',
    icon: const Icon(Icons.volunteer_activism),
    // FANBOX's own section (Okami 2026-12-11: complete
    // enough for its own menu entry, below New Comics):
    // the Feeds page narrowed to the subscribed FANBOX
    // creator profiles — same per-profile feed, same Cards.
    builder: (context) => const FeedsPage(fanboxOnly: true),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/random-fursuit',
    name: 'Random Fursuit',
    icon: const Icon(Icons.shuffle),
    // Plan B for the discarded Fursuit Database: the FurryAPI
    // random photo lives in Feeds, below New Submissions and
    // the Feeds Timeline (task 12).
    builder: (context) => const RandomImagePage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/subscriptions',
    name: 'Subscriptions',
    icon: const Icon(Icons.person_add),
    builder: (context) => const FollowsSubscriptionsPage(),
    unique: true,
    group: _drawerLocalGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/bookmarks',
    name: 'Bookmarks',
    icon: const Icon(Icons.bookmark),
    builder: (context) => const FollowsBookmarkPage(),
    unique: true,
    group: _drawerLocalGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/pools',
    name: 'Pools',
    icon: const Icon(Icons.collections),
    builder: (context) => const PoolsPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInViewer,
  ),
  // §708/§710 Manga / Series side menu (Okami
  // 2026-12-18 23:20 + 23:50 CST), §720 order: Home,
  // Hot, Random, Categories, Search, Favourites,
  // Following (Updates), Status, Subscriptions,
  // Bookmarks, Collections, Profile, Timeline — Status
  // next to Following/Favourites. Own paths so
  // Gallery order never moves; shared Gallery
  // entries hide in this mode.
  NamedRouterDrawerDestination(
    path: '/manga/home',
    name: 'Home',
    icon: const Icon(Icons.home),
    // §1455: Home stays in the Manga menu for
    // solo-pools sources, showing pools like a manga
    // source Home shows series — never Home posts.
    builder: (context) =>
        _mangaPoolsOnly(context) ? const PoolsPage() : const HomePage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInManga,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/hot',
    name: 'Hot',
    icon: const Icon(Icons.whatshot),
    builder: (context) =>
        _mangaPoolsOnly(context) ? const PoolsPage() : const HotPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInMangaFull,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/random',
    name: 'Random',
    icon: const Icon(Icons.shuffle),
    // §719: one manga at random like the MangaDex
    // button, not a random-ordered grid.
    builder: (context) =>
        _mangaPoolsOnly(context) ? const PoolsPage() : const MangaRandomPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInMangaFull,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/categories',
    name: 'Categories',
    icon: const Icon(Icons.category_outlined),
    // §716: ToonKotsu Genres/Themes columns.
    builder: (context) => _mangaPoolsOnly(context)
        ? const PoolsPage()
        : const MangaCategoriesPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInMangaFull,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/search',
    name: 'Search',
    icon: const Icon(Icons.search),
    builder: (context) =>
        _mangaPoolsOnly(context) ? const PoolsPage() : const PostsPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInMangaFull,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/favourites',
    name: 'Favourites',
    icon: const Icon(Icons.favorite),
    // §720: ToonKotsu Favourites are its Library Liked;
    // MangaDex has none and the entry hides there.
    builder: (context) => _mangaPoolsOnly(context)
        ? const PoolsPage()
        : isToonkotsuHost(context.read<IdentityClient>().identity.host)
        ? const MangaStatusPage(
            initialToonkotsuStatus: ToonkotsuLibraryStatus.liked,
            title: 'Favourites',
          )
        : const FavPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: (context) {
      if (!_visibleInMangaFull(context)) return false;
      final Identity identity = context.watch<IdentityClient>().identity;
      if (!_signedIn(context) &&
          !isRule34Host(identity.host) &&
          !isToonkotsuHost(identity.host)) {
        return false;
      }
      return sourceHasFavouritesSection(
        identity.host,
        headers: identity.headers,
      );
    },
  ),
  NamedRouterDrawerDestination(
    path: '/manga/following',
    name: 'Updates',
    icon: const Icon(Icons.people_outline),
    // §714: Updates — new chapters of followed manga.
    builder: (context) => _mangaPoolsOnly(context)
        ? const PoolsPage()
        : const MangaFollowingPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInMangaFull,
  ),
  // §1261/§1262 enmienda (Okami 2026-12-30
  // 19:43 CST): MyGallery follows live at
  // `/user/following` (both sisters); Follows
  // list only there, signed-in, contacts shape.
  NamedRouterDrawerDestination(
    path: '/manga/follows',
    name: 'Follows',
    icon: const Icon(Icons.people),
    builder: (context) => _mangaPoolsOnly(context)
        ? const PoolsPage()
        : const _MyGalleryFollowsPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: (context) =>
        _visibleInMangaFull(context) &&
        _signedIn(context) &&
        isMyGalleryHost(context.watch<IdentityClient>().identity.host),
  ),
  NamedRouterDrawerDestination(
    path: '/manga/status',
    name: 'Status',
    icon: const Icon(Icons.playlist_play),
    // §714: MangaDex Library categories, not Bookmarks.
    builder: (context) =>
        _mangaPoolsOnly(context) ? const PoolsPage() : const MangaStatusPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInMangaFull,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/subscriptions',
    name: 'Subscriptions',
    icon: const Icon(Icons.person_add),
    builder: (context) => const FollowsSubscriptionsPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInManga,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/bookmarks',
    name: 'Bookmarks',
    icon: const Icon(Icons.bookmark),
    builder: (context) => const FollowsBookmarkPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInManga,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/history',
    name: 'History',
    icon: const Icon(Icons.history),
    // §722: only MangaDex/ToonKotsu have own history.
    builder: (context) =>
        _mangaPoolsOnly(context) ? const PoolsPage() : const MangaHistoryPage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: (context) =>
        _visibleInMangaFull(context) &&
        (isMangaDexHost(context.watch<IdentityClient>().identity.host) ||
            isToonkotsuHost(context.watch<IdentityClient>().identity.host)),
  ),
  NamedRouterDrawerDestination(
    path: '/manga/collections',
    name: 'My Pools',
    icon: const Icon(Icons.collections_bookmark_outlined),
    // §722: ToonKotsu Collections go to My Pools, not
    // a separate Collections section.
    builder: (context) => PoolsPage(
      initialMyPools: isToonkotsuHost(
        context.read<IdentityClient>().identity.host,
      ),
    ),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInManga,
  ),
  NamedRouterDrawerDestination(
    path: '/manga/profile',
    name: 'Profile',
    icon: const Icon(Icons.person),
    builder: (context) => _mangaPoolsOnly(context)
        ? const PoolsPage()
        : UserLoadingPage.name(_profileName(context)!),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: (context) =>
        _visibleInMangaFull(context) &&
        sourceHasProfileSection(
          context.watch<IdentityClient>().identity.host,
          headers: context.watch<IdentityClient>().identity.headers,
        ) &&
        _profileName(context) != null &&
        _signedIn(context),
  ),
  NamedRouterDrawerDestination(
    path: '/manga/timeline',
    name: 'Timeline',
    icon: const Icon(Icons.feed),
    builder: (context) => _mangaPoolsOnly(context)
        ? const PoolsPage()
        : const FollowsTimelinePage(),
    unique: true,
    group: _drawerDiscoveryGroup,
    visible: _visibleInMangaFull,
  ),
  NamedRouterDrawerDestination(
    path: '/wiki',
    name: 'Wiki / Tags',
    icon: const Icon(Icons.menu_book),
    // The Gallery wiki (Part C): the tag's about, scoped to
    // the current gallery source's wiki only (e621 wiki for
    // e621/blep.art, the Philomena tag description for
    // Philomena hosts, WikiFur + Wikipedia as fallback) —
    // plus the downloaded wikis for this source.
    builder: (context) => const WikiTagsPage(),
    unique: true,
    group: _drawerForumGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/forum',
    name: 'Forum',
    icon: const Icon(Icons.forum),
    builder: (context) => const TopicsPage(),
    unique: true,
    group: _drawerForumGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/all-works',
    name: 'All',
    icon: const Icon(Icons.grid_view),
    builder: (context) => const PublishedWorksPage(),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/commissions',
    name: 'Commissions',
    icon: const Icon(Icons.handshake),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.commission),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/artworks',
    name: 'Artworks',
    icon: const Icon(Icons.palette),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.artwork),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/comics',
    name: 'Comics',
    icon: const Icon(Icons.auto_stories),
    builder: (context) => const CreatorComicsPage(),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/fiction/comics',
    name: 'Comics',
    icon: const Icon(Icons.auto_stories),
    builder: (context) => const CreatorComicsPage(scope: 'fiction'),
    group: _drawerCharactersGroup,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/art-trades',
    name: 'Art Trades',
    icon: const Icon(Icons.swap_horiz),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.artTrade),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/fan-arts',
    name: 'Fan Arts',
    icon: const Icon(Icons.favorite),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.fanArt),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/ych',
    name: 'YCH',
    icon: const Icon(Icons.auto_awesome),
    builder: (context) => const PublishedWorksPage(kind: PublishedWorkKind.ych),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/music-video',
    name: 'Music / Video',
    icon: const Icon(Icons.library_music),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.musicVideo),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/writing',
    name: 'Writing',
    icon: const Icon(Icons.menu_book),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.writing),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/crafting',
    name: 'Crafting',
    icon: const Icon(Icons.handyman),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.crafting),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/photography',
    name: 'Photography',
    icon: const Icon(Icons.photo_camera),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.photography),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/mixed-media-others',
    name: 'Mixed Media / Others',
    icon: const Icon(Icons.category),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.mixedMediaOthers),
    group: _drawerCreatorWorksGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/requests',
    name: 'Requests',
    icon: const Icon(Icons.mark_email_unread_outlined),
    builder: (context) => WorksPage(
      kinds: [
        StudioWorkKind.request,
        StudioWorkKind.trade,
        StudioWorkKind.personal,
      ],
      title: context.tr('Requests'),
    ),
    group: _drawerCreatorWorkflowGroup,
    visible: _visibleInCreator,
  ),
  // Task 7: commission platforms as manual/link entries over
  // the existing Requests works (no platform automation).
  NamedRouterDrawerDestination(
    path: '/commission-platforms',
    name: 'Commission platforms',
    icon: const Icon(Icons.storefront_outlined),
    builder: (context) => const CommissionPlatformsPage(),
    group: _drawerCreatorShopGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/projects',
    name: 'Projects',
    icon: const Icon(Icons.assignment_outlined),
    builder: (context) => WorksPage(
      kinds: [StudioWorkKind.project],
      title: context.tr('Projects'),
    ),
    group: _drawerCreatorWorkflowGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/custom-templates',
    name: 'Custom Templates',
    icon: const Icon(Icons.request_page),
    builder: (context) => const CustomRequestsPage(),
    group: _drawerCreatorWorkflowGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/calculator',
    name: 'Price calculator',
    icon: const Icon(Icons.calculate),
    builder: (context) => const PriceCalculatorPage(),
    group: _drawerCreatorToolsGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/references',
    name: 'References',
    icon: const Icon(Icons.collections_bookmark),
    builder: (context) => const ReferencesPage(),
    group: _drawerCreatorToolsGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/finished',
    name: 'Finished',
    icon: const Icon(Icons.check_circle),
    builder: (context) => const FinishedPage(),
    group: _drawerCreatorWorkflowGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/unfinished',
    name: 'Unfinished',
    icon: const Icon(Icons.pending_actions),
    builder: (context) => const UnfinishedPage(),
    group: _drawerCreatorWorkflowGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/upload',
    name: 'Submit',
    icon: const Icon(Icons.cloud_upload),
    builder: (context) => const UploadPage(),
    unique: true,
    group: _drawerCreatorWorkflowGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/materials',
    name: 'Materials / Shop Lists',
    icon: const Icon(Icons.inventory_2),
    // §155/§326: Materials is a creator-only category; in
    // the §326 order it sits in the last Creator block with
    // Commission platforms, Services / Subscriptions and
    // Shop Lists, above the shared bottom block.
    visible: _visibleInCreator,
    builder: (context) => const MaterialsPage(),
    group: _drawerCreatorShopGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/shop-lists',
    name: 'Shop Lists',
    icon: const Icon(Icons.shopping_cart_outlined),
    visible: _visibleInCreator,
    builder: (context) => const ShopListsPage(),
    group: _drawerCreatorShopGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/services',
    name: 'Services / Subscriptions',
    icon: const Icon(Icons.subscriptions_outlined),
    visible: _visibleInCreator,
    builder: (context) => const ServicesPage(),
    group: _drawerCreatorShopGroup,
  ),
  // Characters section replaced by one section per type
  // (Okami, 2026-12-07); existing data keeps its types.
  NamedRouterDrawerDestination(
    path: '/characters/fursona-ponysona',
    name: 'Fursona / Ponysona',
    icon: const Icon(Icons.pets),
    builder: (context) =>
        const CharactersPage(section: CharacterSection.fursonaPonysona),
    group: _drawerCharactersGroup,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/characters/original',
    name: 'Original Characters',
    icon: const Icon(Icons.person),
    builder: (context) =>
        const CharactersPage(section: CharacterSection.original),
    group: _drawerCharactersGroup,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/characters/roleplay',
    name: 'Roleplay Characters',
    icon: const CharacterTypeIcon(CharacterType.roleplay),
    builder: (context) =>
        const CharactersPage(section: CharacterSection.roleplay),
    group: _drawerCharactersGroup,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/characters/media',
    name: 'Media Characters',
    icon: const Icon(Icons.movie),
    builder: (context) => const CharactersPage(section: CharacterSection.media),
    group: _drawerCharactersGroup,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/stories',
    name: 'Stories / Fanfics',
    icon: const Icon(Icons.menu_book),
    // Writing, continued by chapters, with a cast of characters
    // — characters mode only, like the Characters gallery.
    builder: (context) => const StoriesPage(),
    group: _drawerCharactersGroup,
    unique: true,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/lore',
    name: 'Lore / Wiki',
    icon: const Icon(Icons.auto_stories),
    // The Lore / Wiki section (round 25): lore about
    // characters, places and more, written with the journal
    // text engine, importable from the Feeds wiki search.
    // Characters mode only, near Stories (Okami, 2026-12-04).
    // The page is agent E's LoreWikiPage
    // (lib/studio/widget/lore.dart).
    builder: (context) => const LoreWikiPage(),
    group: _drawerCharactersGroup,
    unique: true,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/missions-quests',
    name: 'Missions / Quests',
    icon: const Icon(Icons.explore_outlined),
    // §218: Fiction's roleplay counterpart of Tasks / Events
    // — mission tasks and quests (adventures), linking
    // characters, Stories and Lore. Same shared page/editor.
    builder: (context) =>
        const StudioTasksPage(scope: StudioTaskScope.missions),
    group: _drawerCharactersGroup,
    unique: true,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/roll-a-dice',
    name: 'Roll a Dice',
    icon: const Icon(Icons.casino),
    // §221: Fiction roleplay dice (APIVerve notation,
    // rolled locally — that API needs the user's own key).
    builder: (context) => const RollADicePage(),
    group: _drawerCharactersGroup,
    unique: true,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/stories/favorites',
    name: 'Favorites',
    icon: const Icon(Icons.favorite),
    builder: (context) => const StoriesPage(initialMark: 'favorites'),
    group: _drawerCharactersGroup,
    unique: true,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/fiction/gallery-favourites',
    name: 'Gallery Favourites & Bookmarks',
    icon: const Icon(Icons.favorite),
    // §385: Fiction's own Gallery Favourites & Bookmarks —
    // Characters (F-List favourites/bookmarks) and Writing
    // (writing favourites/bookmarks from the other Gallery
    // sources), never recent posts mixed in.
    builder: (context) => const FictionGalleryFavouritesPage(),
    group: _drawerCharactersGroup,
    unique: true,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/stories/read',
    name: 'Read',
    icon: const Icon(Icons.done_all),
    // Read is the mark-as-read flag, distinct from global
    // browsing History.
    builder: (context) => const StoriesPage(initialMark: 'read'),
    group: _drawerCharactersGroup,
    unique: true,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/stories/watch-later',
    name: 'Watch Later',
    icon: const Icon(Icons.watch_later),
    builder: (context) => const StoriesPage(initialMark: 'watchLater'),
    group: _drawerCharactersGroup,
    unique: true,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds',
    name: 'Feeds',
    icon: const Icon(Icons.rss_feed),
    // The real feeds page (round 24, W3): subscribed RSS/Atom
    // feeds, aggregated items, manual refresh, and the wiki
    // search from the feeds-mode Search. Unique, like the other
    // top-level pages, so it shows as selected while open — the
    // category entries below are the same page pre-filtered.
    builder: (context) => const FeedsPage(),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/nsfw',
    name: 'NSFW Feeds',
    icon: const Icon(Icons.visibility_off_outlined),
    builder: (context) => const NsfwSectionPage(mode: 'Feeds'),
    unique: true,
    group: _drawerFeedsGroup,
    // NSFW off: the NSFW section entry does not appear
    // (Okami 2026-12-12 §130).
    visible: (context) =>
        _visibleInFeeds(context) &&
        !context.watch<Settings>().hideNsfwPublished.value,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/news',
    name: 'News',
    icon: const Icon(Icons.newspaper),
    builder: (context) => const FeedsPage(initialCategory: FeedCategory.news),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/music',
    name: 'Music',
    icon: const Icon(Icons.music_note),
    builder: (context) => const FeedsPage(initialCategory: FeedCategory.music),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/videos',
    name: 'Videos',
    icon: const Icon(Icons.ondemand_video),
    builder: (context) => const FeedsPage(initialCategory: FeedCategory.videos),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/projects',
    name: 'Projects',
    icon: const Icon(Icons.build),
    builder: (context) =>
        const FeedsPage(initialCategory: FeedCategory.projects),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/games',
    name: 'Games',
    icon: const Icon(Icons.sports_esports),
    builder: (context) => const FeedsPage(initialCategory: FeedCategory.games),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/community',
    name: 'Community',
    icon: const Icon(Icons.groups),
    builder: (context) =>
        const FeedsPage(initialCategory: FeedCategory.community),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/general',
    name: 'General',
    icon: const Icon(Icons.dashboard),
    builder: (context) =>
        const FeedsPage(initialCategory: FeedCategory.general),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/wiki',
    name: 'Wiki',
    icon: const Icon(Icons.menu_book),
    // The feeds search, opened straight on the Wikis tab
    // (WikiFur EN/ES + MLP Fandom wiki) instead of the feed
    // items tab the /search entry opens.
    builder: (context) =>
        const FeedsSearchPage(initialTab: FeedsSearchTab.wikis),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/favorites',
    name: 'Feed Favorites',
    icon: const Icon(Icons.favorite),
    // The favorited feed items and journals (round 25), with a
    // Watch Later filter inside. Named 'Feed Favorites' (not
    // 'Favorites') because the viewer-mode Favorites entry
    // shares the drawer in other modes — the feeds one must
    // stay distinguishable.
    builder: (context) => const FeedFavoritesPage(),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/watch-later',
    name: 'Feed Watch Later',
    icon: const Icon(Icons.watch_later),
    builder: (context) => const FeedWatchLaterPage(),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/history',
    name: 'Feed History',
    icon: const Icon(Icons.history),
    // The read feed items and journals (round 25), like the
    // Gallery mode History. Named 'Feed History' (not
    // 'History') because the shared bottom block already has a
    // global History entry — the feeds one must stay
    // distinguishable.
    builder: (context) => const FeedHistoryPage(),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/saved',
    name: 'Feed Saved',
    icon: const Icon(Icons.download),
    // The downloaded feed items and wiki articles (Part C):
    // the offline copies, newest download first. Named 'Feed
    // Saved' like the other feeds sections, and reachable from
    // the Feeds page's Saved button and Saved chip too.
    builder: (context) => const FeedSavedPage(),
    unique: true,
    group: _drawerFeedsGroup,
    visible: _visibleInFeeds,
  ),
  // §369 Multimedia mode: Music/Video/Radio/Streaming are
  // drawer categories in their own mode, not segmented
  // buttons, with Favourites, playback History and Watch
  // Later beside them like Feeds. Same Playlist folders,
  // items and covers underneath — nothing migrates away.
  NamedRouterDrawerDestination(
    path: '/multimedia/music',
    name: 'Music',
    icon: const Icon(Icons.music_note),
    builder: (context) => PlaylistPage(
      title: context.tr('Music'),
      initialSection: PlaylistSection.audio,
    ),
    unique: true,
    group: _drawerMultimediaGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/video',
    name: 'Video',
    icon: const Icon(Icons.play_circle_outline),
    builder: (context) => const PlaylistPage(
      title: 'Video',
      initialSection: PlaylistSection.video,
    ),
    unique: true,
    group: _drawerMultimediaGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/radio',
    name: 'Radio',
    icon: const Icon(Icons.radio),
    builder: (context) => const PlaylistPage(
      title: 'Radio',
      initialSection: PlaylistSection.radio,
    ),
    unique: true,
    group: _drawerMultimediaGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/podcasts',
    name: 'Podcasts',
    icon: const Icon(Icons.podcasts_outlined),
    builder: (context) => const PlaylistPage(
      title: 'Podcasts',
      initialSection: PlaylistSection.podcast,
    ),
    unique: true,
    group: _drawerMultimediaGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/streaming',
    name: 'Streaming',
    icon: const Icon(Icons.live_tv),
    // §724: no Personal Streaming section in the menu;
    // the mode Home is the last selected source. The
    // path stays for legacy/pinned routing only.
    builder: (context) =>
        const StreamingSectionPage(mode: StreamingBrowseMode.newStreams),
    unique: true,
    group: _drawerStreamingGroup,
    visible: (_) => false,
  ),
  // §707: Streaming marks are Streaming-only, like
  // Gallery sections belong to Gallery mode.
  NamedRouterDrawerDestination(
    path: '/streaming/favourites',
    name: 'Favourites',
    icon: const Icon(Icons.favorite),
    builder: (context) => PlaylistPage(
      title: context.tr('Favourites'),
      initialSection: PlaylistSection.favourites,
      streamingMode: true,
    ),
    unique: true,
    group: _drawerStreamingMarksGroup,
    visible: (context) =>
        _visibleInStreaming(context) && !_streamingHasActiveSource(context),
  ),
  NamedRouterDrawerDestination(
    path: '/streaming/history',
    name: 'History',
    icon: const Icon(Icons.history),
    builder: (context) => PlaylistPage(
      title: context.tr('History'),
      initialSection: PlaylistSection.history,
      streamingMode: true,
    ),
    unique: true,
    group: _drawerStreamingMarksGroup,
    visible: (context) =>
        _visibleInStreaming(context) && !_streamingHasActiveSource(context),
  ),
  NamedRouterDrawerDestination(
    path: '/streaming/watch-later',
    name: 'Watch Later',
    icon: const Icon(Icons.watch_later),
    builder: (context) => PlaylistPage(
      title: context.tr('Watch Later'),
      initialSection: PlaylistSection.watchLater,
      streamingMode: true,
    ),
    unique: true,
    group: _drawerStreamingMarksGroup,
    visible: (context) =>
        _visibleInStreaming(context) && !_streamingHasActiveSource(context),
  ),
  // §710: §708 Streaming sections in the side menu
  // (drawer/rail), per active source family — Live,
  // anime/hentai, video, other — never chips above
  // the listing (Okami 2026-12-18 23:50 CST).
  for (final section in streamingDrawerSections())
    NamedRouterDrawerDestination(
      path: section.path,
      name: section.item.label,
      icon: Icon(streamingMenuIcon(section.item.mode)),
      builder: (context) => StreamingSectionPage(
        mode: section.item.mode ?? StreamingBrowseMode.newStreams,
        searchOpen: section.item.mode == null,
      ),
      unique: true,
      group: _drawerStreamingGroup,
      visible: (context) =>
          _visibleStreamingSection(context, section.family, section.item),
    ),
  NamedRouterDrawerDestination(
    path: '/multimedia/new-submissions',
    name: 'New Submissions',
    icon: const Icon(Icons.fiber_new),
    builder: (context) =>
        const NewSubmissionsPage(multimediaNewSubmissions: true),
    unique: true,
    group: _drawerMultimediaGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/timeline',
    name: 'Timeline',
    icon: const Icon(Icons.feed),
    builder: (context) => const NewSubmissionsPage(multimediaTimeline: true),
    unique: true,
    group: _drawerMultimediaGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/gallery-favourites',
    name: 'Gallery Favourites & Bookmarks',
    icon: const Icon(Icons.favorite_border),
    builder: (context) => const NewSubmissionsPage(multimediaFavourites: true),
    unique: true,
    group: _drawerMultimediaMarksGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/favourites',
    name: 'Favourites',
    icon: const Icon(Icons.favorite),
    builder: (context) => PlaylistPage(
      title: context.tr('Favourites'),
      initialSection: PlaylistSection.favourites,
    ),
    unique: true,
    group: _drawerMultimediaMarksGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/history',
    name: 'History',
    icon: const Icon(Icons.history),
    builder: (context) => PlaylistPage(
      title: context.tr('History'),
      initialSection: PlaylistSection.history,
    ),
    unique: true,
    group: _drawerMultimediaMarksGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/multimedia/watch-later',
    name: 'Watch Later',
    icon: const Icon(Icons.watch_later),
    builder: (context) => PlaylistPage(
      title: context.tr('Watch Later'),
      initialSection: PlaylistSection.watchLater,
    ),
    unique: true,
    group: _drawerMultimediaMarksGroup,
    visible: _visibleInMultimedia,
  ),
  NamedRouterDrawerDestination(
    path: '/history',
    name: 'History',
    icon: const Icon(Icons.history),
    // In creator mode this is the studio activity log; in the
    // other modes it stays the browsing history (see
    // PHILOMENA.md round 18). The entry itself never moves — the
    // bottom block is shared by all modes.
    builder: (context) => _drawerMode(context) == DrawerMode.creator
        ? const StudioHistoryPage()
        : const HistoriesPage(),
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/journal',
    name: 'Journal / Notes',
    icon: const Icon(Icons.note),
    // Round 25: the Journal / Notes section moved out of the
    // creator group and became GLOBAL, between History and
    // Tasks — like History and Tasks, it is visible in all
    // modes (the bottom block is shared by all modes).
    builder: (context) => const JournalPage(),
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/wishlist',
    name: 'Wishlist',
    icon: const WishlistIcon(),
    builder: (context) => const WishlistPage(),
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/downloads',
    name: 'Downloads',
    icon: const Icon(Icons.download_outlined),
    builder: (context) => const DownloadsPage(),
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/wallpapers',
    name: 'Wallpapers',
    icon: const Icon(Icons.wallpaper_outlined),
    // §653: general in every mode, beside Downloads.
    builder: (context) => const WallpapersPage(),
    group: _drawerSettingsGroup,
  ),
  // §369: legacy Playlist links/tasks land in Multimedia
  // Music over the same data; the general menu entry is
  // gone because Multimedia is its own mode now.
  RouterDrawerDestination(
    path: '/playlist',
    builder: (context) => PlaylistPage(
      title: context.tr('Music'),
      initialSection: PlaylistSection.audio,
    ),
  ),
  NamedRouterDrawerDestination(
    path: '/reverse-image-search',
    name: 'Reverse image search',
    icon: const Icon(Icons.image_search),
    // §207: FuzzySearch reverse image search (FurAffinity,
    // Weasyl, e621, Twitter) with the user's own API key.
    builder: (context) => const FuzzySearchPage(),
    group: _drawerSettingsGroup,
  ),
  RouterDrawerDestination(
    path: '/blacklist',
    builder: (context) => const DenyListPage(),
  ),
  NamedRouterDrawerDestination(
    path: '/tasks',
    name: 'Tasks / Events',
    icon: const Icon(Icons.task_alt),
    // Task 11: one global Tasks / Events (to-do + calendar) in
    // every mode, replacing the per-mode Tasks pages. Character
    // tasks and the download-jobs queue stay reachable from its
    // app-bar menu, so nothing is orphaned.
    builder: (context) => const StudioTasksPage(),
    enabled: _nonRecursive<StudioTasksPage>,
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/useful-pages',
    name: 'Useful Pages',
    icon: const Icon(Icons.bookmark_add),
    // The user's own saved links (round 24): a local list in
    // every mode, just above Settings and About — the bottom
    // block is shared by all modes, like Tasks.
    builder: (context) => const UsefulPagesPage(),
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/resources',
    name: 'Resources',
    icon: const Icon(Icons.inventory_2),
    // Task 6 (§175): the apps/games/downloads/extensions/mods
    // catalogue, next to Useful Pages in every mode.
    builder: (context) => const ResourcesPage(),
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/contact-list',
    name: 'Contact List',
    icon: const Icon(Icons.contacts),
    // The user's own saved contacts (schema v19): friends,
    // partners, clients and custom categories, by social
    // network, email or phone. Like Useful Pages it lives in
    // the bottom block, in every mode, just below it.
    builder: (context) => const ContactListPage(),
    group: _drawerSettingsGroup,
  ),
  // Task 11: Reminds and Notifications close the menu, in
  // every mode. Reminds = this week by closeness; Notifications
  // = centre with log, novedades, update and Notify me.
  NamedRouterDrawerDestination(
    path: '/reminds',
    name: 'Reminds',
    icon: const Icon(Icons.alarm),
    builder: (context) => const RemindsPage(),
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/notifications',
    name: 'Notifications',
    icon: const Icon(Icons.notifications),
    builder: (context) => const NotificationsCenterPage(),
    group: _drawerSettingsGroup,
  ),
  // §264: Settings, About and How to use? close the drawer.
  NamedRouterDrawerDestination(
    path: '/settings',
    name: 'Settings',
    icon: const Icon(Icons.settings),
    builder: (context) => const SettingsPage(),
    enabled: _nonRecursive<SettingsPage>,
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/about',
    name: 'About',
    icon: const DrawerUpdateIcon(),
    builder: (context) => const AboutPage(),
    group: _drawerSettingsGroup,
  ),
  // Task 8: the guide, in every mode, at the very bottom of the drawer (§264). Pushed, not unique,
  // so the back arrow returns to where the user was.
  NamedRouterDrawerDestination(
    path: '/how-to-use',
    name: 'How to use?',
    icon: const Icon(Icons.help_outline),
    builder: (context) => const HowToUsePage(),
    enabled: _nonRecursive<HowToUsePage>,
    group: _drawerSettingsGroup,
  ),
]);

/// §325 Gallery drawer order, by section (divider only, no
/// names): discovery (Home, Hot, Pools, Pixiv New / Yerf
/// Artists, Search), account (Profile, Favourites, Follows,
/// Post Updates, Comic Updates), local (Subscriptions,
/// Bookmarks, Timeline, Comics Timeline, New Submissions,
/// New Comics), then Wiki / Tags and Forum. Feeds entries
/// keep their established order between local and Wiki.
/// §326 Creator drawer order, same divider-only sections:
/// Home, Search, Timeline (shared entries above), then
/// Projects, Requests, Templates, Unfinished, Finished,
/// Submit; References, Price calculator; All, Artworks,
/// Commissions, Comics, Fan Arts, YCH, Art Trades,
/// Photography, Crafting, Music / Video, Writing, Mixed
/// Media / Others; Commission platforms, Materials / Shop
/// Lists, Services / Subscriptions, Shop Lists. Creator
/// entries are invisible in the other modes, so their ranks
/// interleave without moving Gallery/Feeds; the shared
/// bottom block (History … How to use?) stays last.
int _destinationRank(String? path) {
  // §710: Streaming family sections rank in their
  // family's exact menu order; Manga/Series paths
  // rank in Okami's exact order below. Both sit
  // above the shared bottom block (110+).
  if (path != null && path.startsWith('/streaming/')) {
    final sections = streamingDrawerSections();
    final int index = sections.indexWhere((e) => e.path == path);
    if (index >= 0) {
      final family = sections[index].family;
      final int familyIndex = sections
          .where((e) => e.family == family)
          .toList()
          .indexWhere((e) => e.path == path);
      return 90 + familyIndex;
    }
  }
  return switch (path) {
    '/' => 0,
    '/hot' => 1,
    '/pools' => 2,
    '/newest-by-users' => 3,
    '/r18-new' => 4,
    '/r18-following' => 5,
    '/r18-rankings' => 6,
    '/yerf/artists' => 7,
    '/pawchive/artists' => 7,
    '/itaku/artists' => 7,
    '/search' => 8,
    '/profile' => 10,
    '/favorites' => 11,
    '/follows' => 12,
    '/newest-followed' => 13,
    '/comic-updates' => 14,
    '/subscriptions' => 20,
    '/bookmarks' => 21,
    '/timeline' => 22,
    '/gallery/comics-timeline' => 23,
    '/gallery/new-submissions' => 24,
    '/gallery/new-comics' => 25,
    '/new-submissions' => 30,
    '/feeds/new-comics' => 31,
    '/feeds/timeline' => 32,
    '/feeds/comics-timeline' => 33,
    '/feeds/gallery-favourites' => 34,
    '/feeds/fanbox' => 35,
    '/feeds/random-fursuit' => 36,
    '/wiki' => 40,
    '/forum' => 41,
    '/projects' => 50,
    '/requests' => 51,
    '/custom-templates' => 52,
    '/unfinished' => 53,
    '/finished' => 54,
    '/upload' => 55,
    '/references' => 60,
    '/calculator' => 61,
    '/all-works' => 70,
    '/artworks' => 71,
    '/commissions' => 72,
    '/comics' => 73,
    '/fan-arts' => 74,
    '/ych' => 75,
    '/art-trades' => 76,
    '/photography' => 77,
    '/crafting' => 78,
    '/music-video' => 79,
    '/writing' => 80,
    '/mixed-media-others' => 81,
    '/commission-platforms' => 90,
    '/materials' => 91,
    '/services' => 92,
    '/shop-lists' => 93,
    '/multimedia/music' => 94,
    '/multimedia/video' => 95,
    '/multimedia/radio' => 96,
    // §431: Podcasts sits between Radio and Streaming in
    // the Multimedia menu — without a rank it fell to the
    // very bottom, out of sight.
    '/multimedia/podcasts' => 97,
    '/multimedia/streaming' => 98,
    '/multimedia/new-submissions' => 99,
    '/multimedia/timeline' => 100,
    '/multimedia/gallery-favourites' => 101,
    '/multimedia/favourites' => 102,
    '/multimedia/history' => 103,
    '/multimedia/watch-later' => 104,
    '/streaming/favourites' => 105,
    '/streaming/history' => 106,
    '/streaming/watch-later' => 107,
    '/manga/home' => 0,
    '/manga/hot' => 1,
    '/manga/random' => 2,
    '/manga/categories' => 3,
    '/manga/search' => 4,
    // §720: Status sits with Favourites/Following.
    '/manga/favourites' => 5,
    '/manga/following' => 6,
    '/manga/status' => 7,
    '/manga/subscriptions' => 8,
    '/manga/bookmarks' => 9,
    '/manga/history' => 10,
    '/manga/collections' => 11,
    '/manga/profile' => 11,
    '/manga/timeline' => 12,
    _ => 110,
  };
}

List<RouterDrawerDestination> _orderedDestinations(
  List<RouterDrawerDestination> destinations,
) {
  final List<(int, RouterDrawerDestination)> indexed = [
    for (int i = 0; i < destinations.length; i++) (i, destinations[i]),
  ];
  indexed.sort((a, b) {
    final int rank = _destinationRank(
      a.$2.path,
    ).compareTo(_destinationRank(b.$2.path));
    return rank != 0 ? rank : a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

bool _nonRecursive<T extends Widget>(BuildContext context) =>
    context.findAncestorWidgetOfExactType<T>() == null;

/// Root destinations plus user-created Feed/Creator categories.
/// Custom feed categories sit after General; custom Creator
/// categories sit in the §326 works block, after Mixed
/// Media / Others and before the shop block.
List<RouterDrawerDestination> rootDestinationsWithCustomCategories({
  required List<CustomCategoryDefinition> feedCategories,
  required List<CustomCategoryDefinition> creatorCategories,
  List<String> pinnedMultimediaSources = const [],
  String activeStreamingSource = '',
}) {
  final List<RouterDrawerDestination> destinations = [];
  for (final RouterDrawerDestination destination in rootDestintations) {
    destinations.add(destination);
    if (destination.path == '/mixed-media-others') {
      for (final CustomCategoryDefinition category in creatorCategories) {
        destinations.add(
          NamedRouterDrawerDestination(
            path: '/creator/category/${category.encodedName}',
            name: category.label,
            icon: CustomCategoryIcon(category: category),
            builder: (context) =>
                PublishedWorksPage(kind: PublishedWorkKind.custom(category)),
            group: _drawerCreatorWorksGroup,
            visible: _visibleInCreator,
          ),
        );
      }
    }
    // §674: pinned (tied) Multimedia sources sit in the
    // Multimedia menu right after Streaming; tap opens
    // that account. Unpinning removes the shortcut.
    if (destination.path == '/multimedia/streaming') {
      for (final String pin in pinnedMultimediaSources) {
        final List<String> parts = pin.split('|');
        final int? id = int.tryParse(parts.first);
        if (id == null) continue;
        final String category = parts.length > 1 ? parts[1] : '';
        final String name = parts.length > 2 && parts[2].isNotEmpty
            ? parts[2]
            : 'Pinned source';
        destinations.add(
          NamedRouterDrawerDestination(
            path: '/multimedia/pinned/$id',
            name: name,
            icon: Icon(switch (category) {
              'music' => Icons.music_note,
              'radio' => Icons.radio,
              'podcast' => Icons.podcasts_outlined,
              'video' => Icons.play_circle_outline,
              _ => Icons.live_tv,
            }),
            builder: (context) => PinnedMultimediaSourcePage(sourceId: id),
            unique: true,
            group: category == 'streaming'
                ? _drawerStreamingGroup
                : _drawerMultimediaGroup,
            // §710: the Streaming side menu is the
            // active source's sections; pinned cards
            // stay on Home / At a glance.
            visible: category == 'streaming'
                ? (_) => false
                : _visibleInMultimedia,
          ),
        );
      }
    }
    if (destination.path == '/feeds/general') {
      for (final CustomCategoryDefinition category in feedCategories) {
        destinations.add(
          NamedRouterDrawerDestination(
            path: '/feeds/category/${category.encodedName}',
            name: category.label,
            icon: CustomCategoryIcon(category: category),
            builder: (context) =>
                FeedsPage(initialCategory: FeedCategory.custom(category)),
            unique: true,
            group: _drawerFeedsGroup,
            visible: _visibleInFeeds,
          ),
        );
      }
    }
  }
  // §723: Streaming sections sit in the active
  // source's exact defined order, not the family
  // union's (AnimeOnsen Random after Search; Kick
  // Events before Profile). Only the streaming-family
  // destinations move, into their own existing slots;
  // every other destination keeps its place.
  final active = streamingActiveSourceParse(activeStreamingSource);
  if (active.kind != null) {
    final List<String> order = streamingDrawerOrderFor(
      active.kind!,
      active.category,
      variant: active.variant,
    );
    bool isStreamingSection(RouterDrawerDestination destination) {
      final String? path = destination.path;
      return path != null &&
          StreamingMenuFamily.values.any(
            (family) => path.startsWith('/streaming/${family.name}/'),
          );
    }

    final List<int> slots = [
      for (int i = 0; i < destinations.length; i++)
        if (isStreamingSection(destinations[i])) i,
    ];
    final List<RouterDrawerDestination> sections = [
      for (final int slot in slots) destinations[slot],
    ];
    int rank(RouterDrawerDestination destination) {
      final int index = order.indexOf(destination.path);
      return index < 0 ? order.length : index;
    }

    final List<(int, RouterDrawerDestination)> indexed = [
      for (int i = 0; i < sections.length; i++) (i, sections[i]),
    ];
    indexed.sort((a, b) {
      final int byRank = rank(a.$2).compareTo(rank(b.$2));
      return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
    });
    for (int i = 0; i < slots.length; i++) {
      destinations[slots[i]] = indexed[i].$2;
    }
  }
  return destinations;
}

/// §324: Followed on a source whose artist follow exists but
/// whose listing is not wired yet (HAR pending), or Bluesky
/// as guest. Honest state, never fake/empty data.
class _FollowedPendingPage extends StatelessWidget {
  const _FollowedPendingPage({
    required this.sourceName,
    this.signInOnly = false,
    this.title = 'Post Updates',
    this.artistsList = false,
  });

  final String sourceName;
  final bool signInOnly;
  final String title;
  final bool artistsList;

  @override
  Widget build(BuildContext context) {
    return AdaptiveScaffold(
      appBar: DefaultAppBar(title: Text(title)),
      drawer: routerDrawerFor(context),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                signInOnly
                    ? 'Sign in to $sourceName to see '
                          'posts from artists you follow there.'
                    : '$sourceName lets you follow artists on its '
                          'site, but FluffyHoofs cannot list '
                          '${artistsList ? 'the artists you follow' : 'their updates'} yet: '
                          'it needs a sanitized HAR of the '
                          '${artistsList ? 'following list' : 'followed feed'} '
                          '(Cookie/Authorization redacted). '
                          'Meanwhile, Subscribe on an artist profile '
                          'keeps them in your local Timeline.',
                textAlign: TextAlign.center,
              ),
              // §395: sign-in state carries its Sign in
              // button for that source.
              if (signInOnly)
                SignInErrorButton(errorText: 'Sign in to $sourceName'),
            ],
          ),
        ),
      ),
    );
  }
}

/// §347 Follows avatar image with the media headers its CDN
/// needs (Pixiv pximg/BOOTH pximg/FurAffinity a. reject bare
/// requests, which left only the initial letter on the phone).
/// Null/empty URL keeps the initial-letter fallback.
ImageProvider? _followAvatarImage(String? url) {
  final String value = url?.trim() ?? '';
  if (value.isEmpty) return null;
  return NetworkImage(resolveMediaUrl(value), headers: mediaHttpHeaders(value));
}

/// §354 Follows of a Dev Tools JSON source: artists from
/// its configured follows endpoint, avatar + big name,
/// tap opens the profile, Remove unfollows when a follow
/// endpoint is also declared.
class _JsonGalleryFollowsPage extends StatefulWidget {
  const _JsonGalleryFollowsPage();

  @override
  State<_JsonGalleryFollowsPage> createState() =>
      _JsonGalleryFollowsPageState();
}

class _JsonGalleryFollowsPageState extends State<_JsonGalleryFollowsPage> {
  late Future<List<JsonGalleryArtist>> _follows;
  final Set<String> _removed = {};
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follows = context.read<Client>().users.jsonGalleryFollows();
  }

  Future<void> _remove(JsonGalleryArtist artist) async {
    setState(() => _removing.add(artist.name));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: 0,
          name: artist.name,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (mounted) setState(() => _removed.add(artist.name));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _removing.remove(artist.name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final JsonGallerySpec? spec = jsonGallerySpecForHost(
      context.watch<IdentityClient>().identity.host,
    );
    return AdaptiveScaffold(
      appBar: DefaultAppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: FutureBuilder<List<JsonGalleryArtist>>(
        future: _follows,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${snapshot.error}', textAlign: TextAlign.center),
              ),
            );
          }
          final List<JsonGalleryArtist> follows = [
            for (final JsonGalleryArtist a
                in snapshot.data ?? const <JsonGalleryArtist>[])
              if (!_removed.contains(a.name)) a,
          ];
          if (follows.isEmpty) {
            return Center(child: Text(context.tr('No follows yet')));
          }
          return ListView.builder(
            itemCount: follows.length,
            itemBuilder: (context, index) {
              final JsonGalleryArtist follow = follows[index];
              return ListTile(
                leading: CircleAvatar(
                  radius: 24,
                  backgroundImage: _followAvatarImage(follow.avatar),
                  child: follow.avatar == null
                      ? Text(follow.name.characters.first.toUpperCase())
                      : null,
                ),
                title: Text(
                  follow.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                trailing: (spec?.hasFollow ?? false)
                    ? TextButton(
                        onPressed: _removing.contains(follow.name)
                            ? null
                            : () => _remove(follow),
                        child: Text(context.tr('Remove')),
                      )
                    : const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => UserLoadingPage.name(follow.name),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// §325 Bluesky Follows: the real followed-artists list
/// (`app.bsky.graph.getFollows`, public read), avatar + big
/// name like FANBOX Follows; tap opens the profile.
class _BlueskyFollowsPage extends StatefulWidget {
  const _BlueskyFollowsPage({required this.handle});

  final String handle;

  @override
  State<_BlueskyFollowsPage> createState() => _BlueskyFollowsPageState();
}

class _BlueskyFollowsPageState extends State<_BlueskyFollowsPage> {
  late final Future<List<({String handle, String name, String? avatar})>>
  _follows = _load();

  Future<List<({String handle, String name, String? avatar})>> _load() async {
    final BlueskyApiClient api = BlueskyApiClient(dio: Dio());
    final Map<String, dynamic> json = await api.get(
      'app.bsky.graph.getFollows',
      queryParameters: {'actor': widget.handle, 'limit': 100},
    );
    final Object? follows = json['follows'];
    return [
      if (follows is List)
        for (final Object? entry in follows)
          if (entry is Map && entry['handle'] is String)
            (
              handle: entry['handle'] as String,
              name: (entry['displayName'] as String?)?.isNotEmpty == true
                  ? entry['displayName'] as String
                  : entry['handle'] as String,
              avatar: entry['avatar'] as String?,
            ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveScaffold(
      appBar: DefaultAppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: FutureBuilder<List<({String handle, String name, String? avatar})>>(
        future: _follows,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.tr(
                    'Could not load your Bluesky follows. Check your connection or sign in again in Edit account.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final follows = snapshot.data ?? const [];
          if (follows.isEmpty) {
            return Center(child: Text(context.tr('No follows yet')));
          }
          return ListView.builder(
            itemCount: follows.length,
            itemBuilder: (context, index) {
              final follow = follows[index];
              return ListTile(
                leading: CircleAvatar(
                  radius: 24,
                  backgroundImage: follow.avatar == null
                      ? null
                      : _followAvatarImage(follow.avatar!),
                  child: follow.avatar == null
                      ? Text(follow.name.characters.first.toUpperCase())
                      : null,
                ),
                title: Text(
                  follow.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text('@${follow.handle}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => UserLoadingPage.name(follow.handle),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// §329 FurAffinity Follows: the real watched-artists list
/// (`/controls/buddylist/`, HAR 2026-12-14: 100 per page,
/// paginated), avatar + big name, tap opens the profile,
/// Remove POSTs unwatch with that page's nonce (§332).
class _FurAffinityFollowsPage extends StatefulWidget {
  const _FurAffinityFollowsPage();

  @override
  State<_FurAffinityFollowsPage> createState() =>
      _FurAffinityFollowsPageState();
}

class _FurAffinityFollowsPageState extends State<_FurAffinityFollowsPage> {
  final List<FurAffinityWatch> _watches = [];
  int _page = 0;
  int _totalPages = 1;
  bool _loading = false;
  String? _error;
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_page == 0 && !_loading) _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _page >= _totalPages) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await context.read<Client>().users.furAffinityFollows(
        page: _page + 1,
      );
      if (!mounted) return;
      setState(() {
        _page++;
        _totalPages = result.totalPages;
        final Set<String> seen = {
          for (final FurAffinityWatch w in _watches) w.username,
        };
        _watches.addAll(result.watches.where((w) => seen.add(w.username)));
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _remove(FurAffinityWatch watch) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _removing.add(watch.username));
    try {
      await context.read<Client>().users.furAffinityUnwatch(watch);
      if (!mounted) return;
      setState(() => _watches.removeWhere((w) => w.username == watch.username));
      messenger.showSnackBar(
        SnackBar(content: Text('Unwatched ${watch.displayName}')),
      );
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text('$e'),
          // §395: sign-in error carries its Sign in
          // button for that source.
          action: sessionErrorNeedsSignIn('$e')
              ? SnackBarAction(
                  label: context.tr('Sign in'),
                  onPressed: () => openIdentitySignIn(
                    context,
                    context.read<IdentityClient>().identity,
                  ),
                )
              : null,
        ),
      );
    } finally {
      if (mounted) setState(() => _removing.remove(watch.username));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveScaffold(
      appBar: DefaultAppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _watches.isEmpty && _loading
          ? const Center(child: HexagonalLoadingIndicator())
          : _watches.isEmpty && _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    SignInErrorButton(errorText: _error!, onRetry: _loadMore),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: _loadMore,
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : _watches.isEmpty
          ? Center(child: Text(context.tr('No follows yet')))
          : ListView.builder(
              itemCount: _watches.length + 1,
              itemBuilder: (context, index) {
                if (index == _watches.length) {
                  if (_page >= _totalPages) {
                    return const SizedBox(height: 24);
                  }
                  return AutoLoadMoreFooter(
                    onLoadMore: _loadMore,
                    loading: _loading,
                    error: _error,
                  );
                }
                final FurAffinityWatch watch = _watches[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    backgroundImage: watch.avatarUrl == null
                        ? null
                        : _followAvatarImage(watch.avatarUrl!),
                    child: watch.avatarUrl == null
                        ? Text(watch.displayName.characters.first.toUpperCase())
                        : null,
                  ),
                  title: Text(
                    watch.displayName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle: Text('@${watch.username}'),
                  trailing: TextButton(
                    onPressed: _removing.contains(watch.username)
                        ? null
                        : () => _remove(watch),
                    child: Text(context.tr('Remove')),
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => UserLoadingPage.name(watch.username),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// §330 Weasyl Follows: artists followed on Weasyl itself,
/// avatar + name, tap profile, Remove unfollows for real.
/// §1261/§1262 enmienda: MyGallery Follows,
/// contacts shape, tap opens the artist works.
class _MyGalleryFollowsPage extends StatefulWidget {
  const _MyGalleryFollowsPage();

  @override
  State<_MyGalleryFollowsPage> createState() => _MyGalleryFollowsPageState();
}

class _MyGalleryFollowsPageState extends State<_MyGalleryFollowsPage> {
  List<MyGalleryFollow>? _follows;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_follows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final List<MyGalleryFollow> follows = await context
          .read<Client>()
          .users
          .myGalleryFollowsList();
      if (mounted) setState(() => _follows = follows);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<MyGalleryFollow>? follows = _follows;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : follows == null
          ? const Center(child: CircularProgressIndicator())
          : follows.isEmpty
          ? Center(child: Text(context.tr('No followed artists yet')))
          : ListView.builder(
              itemCount: follows.length,
              itemBuilder: (context, index) {
                final MyGalleryFollow follow = follows[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    foregroundImage: follow.avatarUrl == null
                        ? null
                        : _followAvatarImage(follow.avatarUrl!),
                    child: Text(follow.username.characters.first.toUpperCase()),
                  ),
                  title: Text(
                    follow.username,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => PostsPage(
                        params: PostParams(tags: 'artist:${follow.username}'),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _WeasylFollowsPage extends StatefulWidget {
  const _WeasylFollowsPage();

  @override
  State<_WeasylFollowsPage> createState() => _WeasylFollowsPageState();
}

class _WeasylFollowsPageState extends State<_WeasylFollowsPage> {
  List<WeasylFollow>? _follows;
  String? _error;
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_follows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final List<WeasylFollow> follows = await context
          .read<Client>()
          .users
          .weasylFollows();
      if (mounted) setState(() => _follows = follows);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _remove(WeasylFollow follow) async {
    setState(() => _removing.add(follow.username));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: 0,
          name: follow.username,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (!mounted) return;
      setState(() {
        _follows?.remove(follow);
        _removing.remove(follow.username);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unfollowed ${follow.username} on Weasyl')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _removing.remove(follow.username));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<WeasylFollow>? follows = _follows;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),

      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : follows == null
          ? const Center(child: CircularProgressIndicator())
          : follows.isEmpty
          ? Center(child: Text(context.tr('No followed artists yet')))
          : ListView.builder(
              itemCount: follows.length,
              itemBuilder: (context, index) {
                final WeasylFollow follow = follows[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    foregroundImage: follow.avatarUrl == null
                        ? null
                        : _followAvatarImage(follow.avatarUrl!),
                    child: Text(follow.username.characters.first.toUpperCase()),
                  ),
                  title: Text(
                    follow.username,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  trailing: _removing.contains(follow.username)
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => _remove(follow),
                          child: Text(context.tr('Remove')),
                        ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          UserLoadingPage.name(follow.username),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// §335 Inkbunny Follows: watched artists on Inkbunny
/// itself, avatar + big name, tap profile, Remove unwatches.
class _InkbunnyFollowsPage extends StatefulWidget {
  const _InkbunnyFollowsPage();

  @override
  State<_InkbunnyFollowsPage> createState() => _InkbunnyFollowsPageState();
}

class _InkbunnyFollowsPageState extends State<_InkbunnyFollowsPage> {
  List<InkbunnyFollow>? _follows;
  String? _error;
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_follows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final List<InkbunnyFollow> follows = await context
          .read<Client>()
          .users
          .inkbunnyFollows();
      if (mounted) setState(() => _follows = follows);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _remove(InkbunnyFollow follow) async {
    setState(() => _removing.add(follow.username));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: 0,
          name: follow.username,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (!mounted) return;
      setState(() {
        _follows?.remove(follow);
        _removing.remove(follow.username);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unwatched ${follow.username} on Inkbunny')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _removing.remove(follow.username));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<InkbunnyFollow>? follows = _follows;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : follows == null
          ? const Center(child: CircularProgressIndicator())
          : follows.isEmpty
          ? Center(child: Text(context.tr('No watched artists yet')))
          : ListView.builder(
              itemCount: follows.length,
              itemBuilder: (context, index) {
                final InkbunnyFollow follow = follows[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    foregroundImage: follow.avatarUrl == null
                        ? null
                        : _followAvatarImage(follow.avatarUrl!),
                    child: Text(follow.username.characters.first.toUpperCase()),
                  ),
                  title: Text(
                    follow.username,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  trailing: _removing.contains(follow.username)
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => _remove(follow),
                          child: Text(context.tr('Remove')),
                        ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          UserLoadingPage.name(follow.username),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// §336 Tailspace Follows: followed artists on Tailspace
/// itself (Custom Host, no preset), avatar + big name, tap profile, Remove unwatches.
class _TailspaceFollowsPage extends StatefulWidget {
  const _TailspaceFollowsPage();

  @override
  State<_TailspaceFollowsPage> createState() => _TailspaceFollowsPageState();
}

class _TailspaceFollowsPageState extends State<_TailspaceFollowsPage> {
  List<TailspaceFollow>? _follows;
  String? _error;
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_follows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final List<TailspaceFollow> follows = await context
          .read<Client>()
          .users
          .tailspaceFollows();
      if (mounted) setState(() => _follows = follows);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _remove(TailspaceFollow follow) async {
    setState(() => _removing.add(follow.username));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: 0,
          name: follow.username,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (!mounted) return;
      setState(() {
        _follows?.remove(follow);
        _removing.remove(follow.username);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unfollowed ${follow.username} on Tailspace')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _removing.remove(follow.username));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<TailspaceFollow>? follows = _follows;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : follows == null
          ? const Center(child: CircularProgressIndicator())
          : follows.isEmpty
          ? Center(child: Text(context.tr('No followed artists yet')))
          : ListView.builder(
              itemCount: follows.length,
              itemBuilder: (context, index) {
                final TailspaceFollow follow = follows[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    foregroundImage: follow.avatarUrl == null
                        ? null
                        : _followAvatarImage(follow.avatarUrl!),
                    child: Text(follow.username.characters.first.toUpperCase()),
                  ),
                  title: Text(
                    follow.displayName ?? follow.username,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  trailing: _removing.contains(follow.username)
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => _remove(follow),
                          child: Text(context.tr('Remove')),
                        ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          UserLoadingPage.name(follow.username),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// §337 BOOTH Follows: followed shops on BOOTH itself, avatar + big name, tap profile, Remove unwatches.
class _BoothFollowsPage extends StatefulWidget {
  const _BoothFollowsPage();

  @override
  State<_BoothFollowsPage> createState() => _BoothFollowsPageState();
}

class _BoothFollowsPageState extends State<_BoothFollowsPage> {
  List<BoothFollow>? _follows;
  String? _error;
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_follows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final List<BoothFollow> follows = await context
          .read<Client>()
          .users
          .boothFollows();
      if (mounted) setState(() => _follows = follows);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _remove(BoothFollow follow) async {
    setState(() => _removing.add(follow.shop));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: 0,
          name: follow.shop,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (!mounted) return;
      setState(() {
        _follows?.remove(follow);
        _removing.remove(follow.shop);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unfollowed ${follow.shop} on BOOTH')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _removing.remove(follow.shop));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<BoothFollow>? follows = _follows;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : follows == null
          ? const Center(child: CircularProgressIndicator())
          : follows.isEmpty
          ? Center(child: Text(context.tr('No followed artists yet')))
          : ListView.builder(
              itemCount: follows.length,
              itemBuilder: (context, index) {
                final BoothFollow follow = follows[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    foregroundImage: follow.avatarUrl == null
                        ? null
                        : _followAvatarImage(follow.avatarUrl!),
                    child: Text(follow.shop.characters.first.toUpperCase()),
                  ),
                  title: Text(
                    follow.name ?? follow.shop,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  trailing: _removing.contains(follow.shop)
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => _remove(follow),
                          child: Text(context.tr('Remove')),
                        ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => UserLoadingPage.name(follow.shop),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// §477 itch.io Follows: creators followed on itch.io
/// itself, read from the signed-in feed; tap opens the
/// creator. No Remove: follow/unfollow writing is
/// unmapped until a sanitized HAR verifies it.
class _ItchFollowsPage extends StatefulWidget {
  const _ItchFollowsPage();

  @override
  State<_ItchFollowsPage> createState() => _ItchFollowsPageState();
}

class _ItchFollowsPageState extends State<_ItchFollowsPage> {
  List<String>? _follows;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_follows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final List<String> follows = await context
          .read<Client>()
          .users
          .itchFollows();
      if (mounted) setState(() => _follows = follows);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<String>? follows = _follows;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    // §505: a session error gets a real
                    // Sign in button, not only Retry. The
                    // API key alone cannot read follows.
                    if (!hasItchSession(
                      context.read<Client>().identity.headers,
                    )) ...[
                      FilledButton(
                        onPressed: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              // §1136: shared router — desktop
                              // capture on PC, never the mobile
                              // CookieCapturePage (null platform).
                              builder: (context) => hostSessionCapturePage(
                                context,
                                context.read<Client>().identity,
                              ),
                            ),
                          );
                          if (!mounted) return;
                          setState(() => _error = null);
                          _load();
                        },
                        child: Text(context.tr('Sign in on itch.io')),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : follows == null
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: follows.length,
              itemBuilder: (context, index) {
                final String name = follows[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    child: Text(name.characters.first.toUpperCase()),
                  ),
                  title: Text(
                    name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => UserLoadingPage.name(name),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// §338 SoFurry Follows: followed artists on SoFurry
/// itself, avatar + big name, tap profile, Remove unfollows.
class _SoFurryFollowsPage extends StatefulWidget {
  const _SoFurryFollowsPage();

  @override
  State<_SoFurryFollowsPage> createState() => _SoFurryFollowsPageState();
}

class _SoFurryFollowsPageState extends State<_SoFurryFollowsPage> {
  List<SoFurryFollow>? _follows;
  String? _error;
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_follows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final List<SoFurryFollow> follows = await context
          .read<Client>()
          .users
          .soFurryFollows();
      if (mounted) setState(() => _follows = follows);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _remove(SoFurryFollow follow) async {
    setState(() => _removing.add(follow.handle));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: 0,
          name: follow.handle,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (!mounted) return;
      setState(() {
        _follows?.remove(follow);
        _removing.remove(follow.handle);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unfollowed ${follow.displayName} on SoFurry')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _removing.remove(follow.handle));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<SoFurryFollow>? follows = _follows;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : follows == null
          ? const Center(child: CircularProgressIndicator())
          : follows.isEmpty
          ? Center(child: Text(context.tr('No followed artists yet')))
          : ListView.builder(
              itemCount: follows.length,
              itemBuilder: (context, index) {
                final SoFurryFollow follow = follows[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    foregroundImage: follow.avatarUrl == null
                        ? null
                        : _followAvatarImage(follow.avatarUrl!),
                    child: Text(
                      follow.displayName.characters.first.toUpperCase(),
                    ),
                  ),
                  title: Text(
                    follow.displayName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle: Text(
                    [
                      '@${follow.handle}',
                      if (follow.headline != null &&
                          follow.headline!.isNotEmpty)
                        follow.headline!,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _removing.contains(follow.handle)
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => _remove(follow),
                          child: Text(context.tr('Remove')),
                        ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => UserLoadingPage.name(follow.handle),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// §339 WildDream Follows: watched artists on WildDream
/// itself, avatar + big name, tap profile, Remove unwatches.
class _WildDreamFollowsPage extends StatefulWidget {
  const _WildDreamFollowsPage();

  @override
  State<_WildDreamFollowsPage> createState() => _WildDreamFollowsPageState();
}

class _WildDreamFollowsPageState extends State<_WildDreamFollowsPage> {
  List<WildDreamFollow>? _follows;
  String? _error;
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_follows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final List<WildDreamFollow> follows = await context
          .read<Client>()
          .users
          .wildDreamFollows();
      if (mounted) setState(() => _follows = follows);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _remove(WildDreamFollow follow) async {
    setState(() => _removing.add(follow.username));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: follow.id,
          name: follow.username,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (!mounted) return;
      setState(() {
        _follows?.remove(follow);
        _removing.remove(follow.username);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unfollowed ${follow.displayName} on WildDream'),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _removing.remove(follow.username));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<WildDreamFollow>? follows = _follows;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: Text(context.tr('Retry')),
                    ),
                  ],
                ),
              ),
            )
          : follows == null
          ? const Center(child: CircularProgressIndicator())
          : follows.isEmpty
          ? Center(child: Text(context.tr('No followed artists yet')))
          : ListView.builder(
              itemCount: follows.length,
              itemBuilder: (context, index) {
                final WildDreamFollow follow = follows[index];
                return ListTile(
                  leading: CircleAvatar(
                    radius: 24,
                    foregroundImage: follow.avatarUrl == null
                        ? null
                        : _followAvatarImage(follow.avatarUrl!),
                    child: Text(
                      follow.displayName.characters.first.toUpperCase(),
                    ),
                  ),
                  title: Text(
                    follow.displayName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle: Text('@${follow.username}'),
                  trailing: _removing.contains(follow.username)
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => _remove(follow),
                          child: Text(context.tr('Remove')),
                        ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          UserLoadingPage.name(follow.username),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// §333 Itaku Follows: Following / Bookmarked artists on
/// Itaku itself, segmented buttons, avatar + big name.
class _ItakuFollowsPage extends StatefulWidget {
  const _ItakuFollowsPage();

  @override
  State<_ItakuFollowsPage> createState() => _ItakuFollowsPageState();
}

class _ItakuFollowsPageState extends State<_ItakuFollowsPage> {
  List<ItakuFollow>? _following;
  List<ItakuFollow>? _bookmarked;
  bool _showBookmarked = false;
  String? _error;
  final Set<String> _removing = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_following == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final users = context.read<Client>().users;
      final List<ItakuFollow> following = await users.itakuFollowsList();
      List<ItakuFollow> bookmarked = const [];
      try {
        bookmarked = await users.itakuBookmarkedArtistsList();
      } on Object {
        // Bookmarked tab stays empty-honest if folders fail.
      }
      if (mounted) {
        setState(() {
          _following = following;
          _bookmarked = bookmarked;
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _remove(ItakuFollow follow) async {
    setState(() => _removing.add(follow.username));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: 0,
          name: follow.username,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (!mounted) return;
      setState(() {
        _following?.remove(follow);
        _removing.remove(follow.username);
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _removing.remove(follow.username));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<ItakuFollow>? rows = _showBookmarked ? _bookmarked : _following;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: _error != null
          ? Center(child: Text(_error!, textAlign: TextAlign.center))
          : rows == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: Text('Following (${_following?.length ?? 0})'),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text('Bookmarked (${_bookmarked?.length ?? 0})'),
                      ),
                    ],
                    selected: {_showBookmarked},
                    onSelectionChanged: (value) =>
                        setState(() => _showBookmarked = value.first),
                  ),
                ),
                Expanded(
                  child: rows.isEmpty
                      ? Center(child: Text(context.tr('No artists here yet')))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, index) {
                            final ItakuFollow follow = rows[index];
                            return ListTile(
                              leading: CircleAvatar(
                                radius: 24,
                                foregroundImage: follow.avatarUrl == null
                                    ? null
                                    : _followAvatarImage(follow.avatarUrl!),
                                child: Text(
                                  follow.username.characters.first
                                      .toUpperCase(),
                                ),
                              ),
                              title: Text(
                                follow.displayName,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              subtitle: Text('@${follow.username}'),
                              trailing: _showBookmarked
                                  ? null
                                  : _removing.contains(follow.username)
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : TextButton(
                                      onPressed: () => _remove(follow),
                                      child: Text(context.tr('Remove')),
                                    ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) =>
                                      UserLoadingPage.name(follow.username),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

/// §331 Pixiv Follows: following list (not followers),
/// avatar + big name, paginated, tap profile, Remove.
class _PixivFollowsPage extends StatefulWidget {
  const _PixivFollowsPage();

  @override
  State<_PixivFollowsPage> createState() => _PixivFollowsPageState();
}

class _PixivFollowsPageState extends State<_PixivFollowsPage> {
  final List<PixivFollow> _users = [];
  int _total = 0;
  bool _loading = false;
  bool _started = false;
  String? _error;
  final Set<int> _removing = {};
  // §348 My Follows / Suggested Artists (discovery/users).
  bool _showSuggested = false;
  List<PixivFollow>? _suggested;
  bool _loadingSuggested = false;
  String? _suggestedError;
  final Set<int> _followingSuggested = {};
  final Set<int> _followedSuggested = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _loadMore();
    }
  }

  Future<void> _loadSuggested() async {
    if (_loadingSuggested || _suggested != null) return;
    setState(() {
      _loadingSuggested = true;
      _suggestedError = null;
    });
    try {
      final users = await context.read<Client>().users.pixivSuggestedArtists();
      if (!mounted) return;
      setState(() {
        _suggested = users;
        _followedSuggested.addAll(
          users.where((u) => u.isFollowed).map((u) => u.userId),
        );
        _loadingSuggested = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingSuggested = false;
        _suggestedError = '$error';
      });
    }
  }

  Future<void> _followSuggested(PixivFollow user) async {
    setState(() => _followingSuggested.add(user.userId));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: user.userId,
          name: user.userName,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: true,
      );
      if (!mounted) return;
      setState(() {
        _followingSuggested.remove(user.userId);
        _followedSuggested.add(user.userId);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Following ${user.userName} on Pixiv')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _followingSuggested.remove(user.userId));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _loadMore() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await context.read<Client>().users.pixivFollows(
        offset: _users.length,
      );
      if (!mounted) return;
      setState(() {
        _users.addAll(result.users);
        _total = result.total;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _remove(PixivFollow user) async {
    setState(() => _removing.add(user.userId));
    try {
      await context.read<Client>().users.setArtistFollow(
        User(
          id: user.userId,
          name: user.userName,
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      if (!mounted) return;
      setState(() {
        _users.remove(user);
        _total = _total > 0 ? _total - 1 : 0;
        _removing.remove(user.userId);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unfollowed ${user.userName} on Pixiv')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _removing.remove(user.userId));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Follows'))),
      drawer: routerDrawerFor(context),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(context.tr('My Follows')),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(context.tr('Suggested Artists')),
                ),
              ],
              selected: {_showSuggested},
              onSelectionChanged: (selection) {
                setState(() => _showSuggested = selection.first);
                if (_showSuggested) _loadSuggested();
              },
            ),
          ),
          Expanded(
            child: _showSuggested
                ? _suggestedBody()
                : _users.isEmpty && _loading
                ? const Center(child: CircularProgressIndicator())
                : _users.isEmpty && _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _loadMore,
                            child: Text(context.tr('Retry')),
                          ),
                        ],
                      ),
                    ),
                  )
                : _users.isEmpty
                ? Center(child: Text(context.tr('No followed artists yet')))
                : ListView.builder(
                    itemCount: _users.length + 1,
                    itemBuilder: (context, index) {
                      if (index == _users.length) {
                        if (_users.length >= _total) {
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              '${_users.length} of $_total followed artists',
                              textAlign: TextAlign.center,
                            ),
                          );
                        }
                        return AutoLoadMoreFooter(
                          onLoadMore: _loadMore,
                          loading: _loading,
                          error: _error,
                        );
                      }
                      final PixivFollow user = _users[index];
                      return ListTile(
                        leading: CircleAvatar(
                          radius: 24,
                          foregroundImage: user.avatarUrl == null
                              ? null
                              : _followAvatarImage(user.avatarUrl!),
                          child: Text(
                            user.userName.characters.first.toUpperCase(),
                          ),
                        ),
                        title: Text(
                          user.userName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        subtitle: user.pixivId == null
                            ? null
                            : Text('@${user.pixivId}'),
                        trailing: _removing.contains(user.userId)
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : TextButton(
                                onPressed: () => _remove(user),
                                child: Text(context.tr('Remove')),
                              ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => UserLoadingPage(user.userId),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _suggestedBody() {
    if (_loadingSuggested) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_suggestedError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_suggestedError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  setState(() => _suggested = null);
                  _loadSuggested();
                },
                child: Text(context.tr('Retry')),
              ),
            ],
          ),
        ),
      );
    }
    final List<PixivFollow> users = _suggested ?? const [];
    if (users.isEmpty) {
      return Center(child: Text(context.tr('No suggested artists yet')));
    }
    return ListView.builder(
      itemCount: users.length,
      itemBuilder: (context, index) {
        final PixivFollow user = users[index];
        final bool followed = _followedSuggested.contains(user.userId);
        return ListTile(
          leading: CircleAvatar(
            radius: 24,
            foregroundImage: _followAvatarImage(user.avatarUrl),
            child: Text(user.userName.characters.first.toUpperCase()),
          ),
          title: Text(
            user.userName,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          subtitle: user.pixivId == null ? null : Text('@${user.pixivId}'),
          trailing: _followingSuggested.contains(user.userId)
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : FilledButton.tonal(
                  onPressed: followed ? null : () => _followSuggested(user),
                  child: Text(followed ? 'Following' : 'Follow'),
                ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => UserLoadingPage(user.userId),
            ),
          ),
        );
      },
    );
  }
}
