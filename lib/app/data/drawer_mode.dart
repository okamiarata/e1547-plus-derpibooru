import 'package:flutter/material.dart';

/// Which set of sections the navigation drawer shows.
///
/// Stored as a setting (Settings.drawerMode) by enum name (see
/// `createEnumSetting`), so adding modes later never moves a saved
/// value. Modes change the drawer menu and which page the `/` (Home)
/// and `/search` routes open (see `lib/app/data/navigation.dart`);
/// they never change the active source (the source switcher and its
/// status dots are untouched) — and the switcher itself is only
/// shown in viewer mode (see `DefaultAppBar.showIdentitySwitcher`
/// in `lib/shared/widget/appbar.dart`).
///
/// There is no color per mode: the drawer-mode switcher shows the
/// active mode's filled icon in the theme's primary color (see
/// `DrawerModeSwitcher` in `lib/user/widget/drawer.dart`), so the
/// mode is readable at a glance in every theme. Inactive modes
/// use the outlined icon with no color.
enum DrawerMode {
  /// The current viewer functions: browse, search, follows, pools,
  /// forums.
  viewer,

  /// The creator tools: commissions, artworks, requests, projects,
  /// references, finished work, submit and journal.
  creator,

  /// The character gallery: OCs, fursonas and ponysonas.
  characters,

  /// Subscribed feeds: items from the user's feeds, and search
  /// within them plus the wikis (see `FeedsPage` and
  /// `FeedsSearchPage`).
  feeds,

  /// §369: Music, Video, Radio and Streaming categories,
  /// with Favourites, playback History and Watch Later.
  multimedia;

  /// The filled icon shown when this mode is active.
  IconData get icon => switch (this) {
    DrawerMode.viewer => Icons.image,
    DrawerMode.creator => Icons.brush,
    DrawerMode.characters => Icons.pets,
    DrawerMode.feeds => Icons.rss_feed,
    DrawerMode.multimedia => Icons.library_music,
  };

  /// The outlined icon shown when this mode is inactive.
  IconData get outlinedIcon => switch (this) {
    DrawerMode.viewer => Icons.image_outlined,
    DrawerMode.creator => Icons.brush_outlined,
    DrawerMode.characters => Icons.pets_outlined,
    DrawerMode.feeds => Icons.rss_feed_outlined,
    DrawerMode.multimedia => Icons.library_music_outlined,
  };

  /// The tooltip / label for the mode switcher.
  String get label => switch (this) {
    DrawerMode.viewer => 'Gallery',
    DrawerMode.creator => 'Creator',
    DrawerMode.characters => 'Fiction',
    DrawerMode.feeds => 'Feeds',
    DrawerMode.multimedia => 'Multimedia',
  };
}
