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
    builder: (context) => const StudioPlaceholderPage(
      title: 'Commissions',
      description:
          'Commissions you have published on your sources will be '
          'collected here, with tracking and status.',
    ),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/artworks',
    name: 'Artworks',
    icon: const Icon(Icons.palette),
    builder: (context) => const StudioPlaceholderPage(
      title: 'Artworks',
      description:
          'Artworks you have published on your sources will be '
          'collected here.',
    ),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/requests',
    name: 'Requests',
    icon: const Icon(Icons.markunread_mailbox),
    builder: (context) => const StudioPlaceholderPage(
      title: 'Requests',
      description:
          'Commission requests — who asked for them, references, '
          'description, tags, urgency and technique — will be '
          'tracked here.',
    ),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/projects',
    name: 'Projects',
    icon: const Icon(Icons.folder),
    builder: (context) => const StudioPlaceholderPage(
      title: 'Projects',
      description: 'Your art projects will be organized here.',
    ),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/references',
    name: 'References',
    icon: const Icon(Icons.collections_bookmark),
    builder: (context) => const StudioPlaceholderPage(
      title: 'References',
      description:
          'Reference images and links, attachable to a project or '
          'a request, will live here.',
    ),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/finished',
    name: 'Finished',
    icon: const Icon(Icons.check_circle),
    builder: (context) => const StudioPlaceholderPage(
      title: 'Finished',
      description:
          'Finished projects and requests, waiting to be delivered '
          'or published, will wait here.',
    ),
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
    builder: (context) => const StudioPlaceholderPage(
      title: 'Journal / Notes',
      description:
          'Notes and journal entries, linkable to projects and '
          'requests, will live here.',
    ),
    group: _drawerCreatorGroup,
    visible: _visibleInCreator,
  ),
  NamedRouterDrawerDestination(
    path: '/characters',
    name: 'Characters',
    icon: const Icon(Icons.pets),
    builder: (context) => const StudioPlaceholderPage(
      title: 'Characters',
      description:
          'Your characters — OCs, fursonas and ponysonas — will '
          'live here, with their stories, lore and details.',
    ),
    group: _drawerCharactersGroup,
    visible: _visibleInCharacters,
  ),
  NamedRouterDrawerDestination(
    path: '/history',
    name: 'History',
    icon: const Icon(Icons.history),
    builder: (context) => const HistoriesPage(),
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
    builder: (context) => const TasksPage(),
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
