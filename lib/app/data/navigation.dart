import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/task/task.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter/material.dart';

const String _drawerSearchGroup = 'search';
const String _drawerFollowsGroup = 'follows';
const String _drawerCollectionsGroup = 'collections';
const String _drawerCreatorGroup = 'creator';
const String _drawerCharactersGroup = 'characters';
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

bool _visibleInViewerOrCreator(BuildContext context) =>
    _drawerMode(context) != DrawerMode.characters;

final List<RouterDrawerDestination> rootDestintations = [
  NamedRouterDrawerDestination(
    path: '/',
    name: 'Home',
    icon: const Icon(Icons.home),
    builder: (context) => const HomePage(),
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
  NamedRouterDrawerDestination(
    path: '/search',
    name: 'Search',
    icon: const Icon(Icons.search),
    builder: (context) => const PostsPage(),
    group: _drawerSearchGroup,
    visible: _visibleInViewerOrCreator,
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
    path: '/timeline',
    name: 'Timeline',
    icon: const Icon(Icons.feed),
    builder: (context) => const FollowsTimelinePage(),
    unique: true,
    group: _drawerFollowsGroup,
    visible: _visibleInViewerOrCreator,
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
    path: '/forum',
    name: 'Forum',
    icon: const Icon(Icons.forum),
    builder: (context) => const TopicsPage(),
    unique: true,
    group: _drawerCollectionsGroup,
    visible: _visibleInViewer,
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
    path: '/requests',
    name: 'Requests',
    icon: const Icon(Icons.markunread_mailbox),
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
  NamedRouterDrawerDestination(
    path: '/projects',
    name: 'Projects',
    icon: const Icon(Icons.folder),
    builder: (context) =>
        const WorksPage(kinds: [StudioWorkKind.project], title: 'Projects'),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/custom-requests',
    name: 'Custom Requests',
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
    path: '/journal',
    name: 'Journal / Notes',
    icon: const Icon(Icons.note),
    builder: (context) => const JournalPage(),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/characters',
    name: 'Characters',
    icon: const Icon(Icons.pets),
    builder: (context) => const CharactersPage(),
    group: _drawerCharactersGroup,
    visible: _visibleInCharacters,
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
  RouterDrawerDestination(
    path: '/blacklist',
    builder: (context) => const DenyListPage(),
  ),
  NamedRouterDrawerDestination(
    path: '/tasks',
    name: 'Tasks',
    icon: const Icon(Icons.task_alt),
    // In creator mode this is the to-do list with a calendar; in
    // the other modes it stays the download-jobs queue (see
    // PHILOMENA.md round 18). The entry itself never moves — the
    // bottom block is shared by all modes.
    builder: (context) => _drawerMode(context) == DrawerMode.creator
        ? const StudioTasksPage()
        : const TasksPage(),
    enabled: _nonRecursive<TasksPage>,
    group: _drawerSettingsGroup,
  ),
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
];

bool _nonRecursive<T extends Widget>(BuildContext context) =>
    context.findAncestorWidgetOfExactType<T>() == null;
