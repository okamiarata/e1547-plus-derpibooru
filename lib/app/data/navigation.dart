import 'package:e1547/app/data/drawer_mode.dart';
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

const String _drawerSearchGroup = 'search';
const String _drawerFollowsGroup = 'follows';
const String _drawerCollectionsGroup = 'collections';
const String _drawerCreatorGroup = 'creator';
const String _drawerCharactersGroup = 'characters';
const String _drawerFeedsGroup = 'feeds';
const String _drawerSettingsGroup = 'settings';

/// The drawer mode the [RouterDrawer] menu is currently showing.
/// Read through `visible` callbacks so the menu rebuilds when the
/// mode changes (the switcher also calls
/// `RouterDrawerController.refresh()`).
DrawerMode _drawerMode(BuildContext context) =>
    context.watch<Settings>().drawerMode.value;

bool _visibleInViewer(BuildContext context) =>
    _drawerMode(context) == DrawerMode.viewer;

bool _visibleInCreator(BuildContext context) =>
    _drawerMode(context) == DrawerMode.creator;

bool _visibleInCharacters(BuildContext context) =>
    _drawerMode(context) == DrawerMode.characters;

bool _visibleInFeeds(BuildContext context) =>
    _drawerMode(context) == DrawerMode.feeds;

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

final List<RouterDrawerDestination> rootDestintations = [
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
      DrawerMode.creator => const CreatorHomePage(),
      DrawerMode.characters => const CharactersHomePage(),
      DrawerMode.feeds => const FeedsPage(manage: false),
    },
    unique: true,
    group: _drawerSearchGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/hot',
    name: 'Hot',
    icon: const Icon(Icons.whatshot),
    builder: (context) => const HotPage(),
    unique: true,
    group: _drawerSearchGroup,
    visible: _visibleInViewer,
  ),
  // Pixiv "Followed" (/following, Okami 2026-12-10):
  // newest works from followed users only
  // (/ajax/follow_latest/illust|novel). It takes the place
  // Hot R-18 used to have in this drawer (Okami
  // 2026-12-11): there is no separate Hot R-18 entry here
  // — the R-18 popular section lives in its own Pixiv R-18
  // source, and the general Hot now combines the daily and
  // daily R-18 rankings itself when NSFW is on (see the
  // Pixiv ranking read). The `popular.php?mode=r18` link
  // still resolves in-app to the R-18 ranking for that
  // source. Followed is a separate section from
  // Home, which is Discovery; it needs sign-in, and the
  // client says so honestly for guests. In the R-18 source
  // it reads the r18 variant, only while NSFW is on.
  NamedRouterDrawerDestination(
    path: '/newest-followed',
    name: 'Followed',
    icon: const Icon(Icons.people),
    builder: (context) =>
        const PostsPage(params: PostParams(tags: 'pixiv:newest-followed')),
    unique: true,
    group: _drawerSearchGroup,
    visible: (context) =>
        _visibleInViewer(context) &&
        isPixivHost(context.watch<IdentityClient>().identity.host) &&
        (!isPixivR18Host(context.watch<IdentityClient>().identity.host) ||
            !context.watch<Settings>().hideNsfwPublished.value),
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
      group: _drawerSearchGroup,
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
    group: _drawerSearchGroup,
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
      DrawerMode.creator => const CreatorSearchPage(),
      DrawerMode.characters => const CharactersSearchPage(),
      DrawerMode.feeds => const FeedsSearchPage(),
    },
    group: _drawerSearchGroup,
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
    group: _drawerSearchGroup,
    visible: (context) =>
        _visibleInViewer(context) &&
        isYerfHost(context.watch<IdentityClient>().identity.host),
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
    group: _drawerSearchGroup,
    visible: (context) =>
        _visibleInViewer(context) && _profileName(context) != null,
  ),
  NamedRouterDrawerDestination(
    path: '/favorites',
    name: 'Favorites',
    icon: const Icon(Icons.favorite),
    builder: (context) => const FavPage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInViewer,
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
    group: _drawerFollowsGroup,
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
    group: _drawerFollowsGroup,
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
    group: _drawerFollowsGroup,
    visible: _visibleInViewerCreatorOrCharacters,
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
    // with the timelines, before Gallery Favourites.
    builder: (context) => const ComicsTimelinePage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInFeeds,
  ),
  NamedRouterDrawerDestination(
    path: '/feeds/gallery-favourites',
    name: 'Gallery Favourites',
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
    group: _drawerFollowsGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/bookmarks',
    name: 'Bookmarks',
    icon: const Icon(Icons.bookmark),
    builder: (context) => const FollowsBookmarkPage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/pools',
    name: 'Pools',
    icon: const Icon(Icons.collections),
    builder: (context) => const PoolsPage(),
    unique: true,
    group: _drawerCollectionsGroup,
    visible: _visibleInViewer,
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
    group: _drawerCollectionsGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/forum',
    name: 'Forum',
    icon: const Icon(Icons.forum),
    builder: (context) => const TopicsPage(),
    unique: true,
    group: _drawerCollectionsGroup,
    visible: _visibleInViewer,
  ),
  NamedRouterDrawerDestination(
    path: '/all-works',
    name: 'All',
    icon: const Icon(Icons.grid_view),
    builder: (context) => const PublishedWorksPage(),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/commissions',
    name: 'Commissions',
    icon: const Icon(Icons.handshake),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.commission),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/artworks',
    name: 'Artworks',
    icon: const Icon(Icons.palette),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.artwork),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/comics',
    name: 'Comics',
    icon: const Icon(Icons.auto_stories),
    builder: (context) => const CreatorComicsPage(),
    group: _drawerCreatorGroup,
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
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/fan-arts',
    name: 'Fan Arts',
    icon: const Icon(Icons.favorite),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.fanArt),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/ych',
    name: 'YCH',
    icon: const Icon(Icons.auto_awesome),
    builder: (context) => const PublishedWorksPage(kind: PublishedWorkKind.ych),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/music-video',
    name: 'Music / Video',
    icon: const Icon(Icons.library_music),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.musicVideo),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/writing',
    name: 'Writing',
    icon: const Icon(Icons.menu_book),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.writing),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/crafting',
    name: 'Crafting',
    icon: const Icon(Icons.handyman),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.crafting),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/photography',
    name: 'Photography',
    icon: const Icon(Icons.photo_camera),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.photography),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/mixed-media-others',
    name: 'Mixed Media / Others',
    icon: const Icon(Icons.category),
    builder: (context) =>
        const PublishedWorksPage(kind: PublishedWorkKind.mixedMediaOthers),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/requests',
    name: 'Requests',
    icon: const Icon(Icons.mark_email_unread_outlined),
    builder: (context) => const WorksPage(
      kinds: [
        StudioWorkKind.request,
        StudioWorkKind.trade,
        StudioWorkKind.personal,
      ],
      title: 'Requests',
    ),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  // Task 7: commission platforms as manual/link entries over
  // the existing Requests works (no platform automation).
  NamedRouterDrawerDestination(
    path: '/commission-platforms',
    name: 'Commission platforms',
    icon: const Icon(Icons.storefront_outlined),
    builder: (context) => const CommissionPlatformsPage(),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/projects',
    name: 'Projects',
    icon: const Icon(Icons.assignment_outlined),
    builder: (context) =>
        const WorksPage(kinds: [StudioWorkKind.project], title: 'Projects'),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/custom-templates',
    name: 'Custom Templates',
    icon: const Icon(Icons.request_page),
    builder: (context) => const CustomRequestsPage(),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/calculator',
    name: 'Price calculator',
    icon: const Icon(Icons.calculate),
    builder: (context) => const PriceCalculatorPage(),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/references',
    name: 'References',
    icon: const Icon(Icons.collections_bookmark),
    builder: (context) => const ReferencesPage(),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/finished',
    name: 'Finished',
    icon: const Icon(Icons.check_circle),
    builder: (context) => const FinishedPage(),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/unfinished',
    name: 'Unfinished',
    icon: const Icon(Icons.pending_actions),
    builder: (context) => const UnfinishedPage(),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/upload',
    name: 'Submit',
    icon: const Icon(Icons.cloud_upload),
    builder: (context) => const UploadPage(),
    unique: true,
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/materials',
    name: 'Materials / Shop Lists',
    icon: const Icon(Icons.inventory_2),
    // §155 (Okami 2026-12-12): Materials is a creator-only
    // category, so it sits right below Submit in the Creator
    // group — the bottom block below it holds only the general
    // categories shared by all modes.
    visible: _visibleInCreator,
    builder: (context) => const MaterialsPage(),
    group: _drawerCreatorGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/shop-lists',
    name: 'Shop Lists',
    icon: const Icon(Icons.shopping_cart_outlined),
    visible: _visibleInCreator,
    builder: (context) => const ShopListsPage(),
    group: _drawerCreatorGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/services',
    name: 'Services / Subscriptions',
    icon: const Icon(Icons.subscriptions_outlined),
    visible: _visibleInCreator,
    builder: (context) => const ServicesPage(),
    group: _drawerCreatorGroup,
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
    icon: const Icon(Icons.favorite_border),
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
    path: '/playlist',
    name: 'Playlist',
    icon: const Icon(Icons.queue_music),
    // §189: general section in every mode — folders are
    // playlists of songs/videos from Gallery, files or links.
    builder: (context) => const PlaylistPage(),
    group: _drawerSettingsGroup,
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
];

bool _nonRecursive<T extends Widget>(BuildContext context) =>
    context.findAncestorWidgetOfExactType<T>() == null;

/// Root destinations plus user-created Feed/Creator categories.
/// Custom feed categories sit after General; custom Creator
/// categories sit after the built-in Creator sections, matching their built-in groups.
List<RouterDrawerDestination> rootDestinationsWithCustomCategories({
  required List<CustomCategoryDefinition> feedCategories,
  required List<CustomCategoryDefinition> creatorCategories,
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
            group: _drawerCreatorGroup,
            visible: _visibleInCreator,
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
  return destinations;
}
