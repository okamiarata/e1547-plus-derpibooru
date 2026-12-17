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
  /// §383: mode homes are titled with the mode name
  /// plus Home (Creator Home, Fiction Home,
  /// Multimedia Home); Gallery/Feeds are exempt.
  String get homeTitle => '$label Home';

  String get label => switch (this) {
    DrawerMode.viewer => 'Gallery',
    DrawerMode.creator => 'Creator',
    DrawerMode.characters => 'Fiction',
    DrawerMode.feeds => 'Feeds',
    DrawerMode.multimedia => 'Multimedia',
  };
}

/// §393: the mode of ONE split-view panel. The primary panel
/// mirrors the stored drawer mode; the secondary panel carries
/// its own mode so both panels navigate independently. Code
/// that decides per-mode UI reads this scope first and only
/// falls back to the global setting outside a panel.
class DrawerModeScope extends InheritedWidget {
  const DrawerModeScope({
    super.key,
    required this.mode,
    required this.onModeChanged,
    this.isSecondaryPanel = false,
    this.identityId = 0,
    this.onIdentityChanged,
    required super.child,
  });

  final DrawerMode mode;
  final ValueChanged<DrawerMode> onModeChanged;

  /// The secondary panel owns its overlay drawer even while
  /// the primary menu is collapsed to its rail (§373's one
  /// menu belongs to the primary panel).
  final bool isSecondaryPanel;

  /// §605/§609: this panel/tab's own source (identity id;
  /// 0 = the primary source) and how a source switch
  /// inside it is stored. When [onIdentityChanged] is set,
  /// switching source here never touches the primary
  /// panel, other tabs, or the split panel: each keeps
  /// its exact account for like/bookmark.
  final int identityId;
  final ValueChanged<int>? onIdentityChanged;

  static DrawerModeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DrawerModeScope>();

  @override
  bool updateShouldNotify(DrawerModeScope oldWidget) =>
      mode != oldWidget.mode ||
      isSecondaryPanel != oldWidget.isSecondaryPanel ||
      identityId != oldWidget.identityId;
}

/// §609: launch arguments of a detached tab window.
class DetachedTabArgs {
  static DrawerMode? mode;
  static int identityId = 0;
  static String route = '/';
  static bool isDetached = false;

  static void parse(List<String> args) {
    final int i = args.indexOf('--fluffyhoofs-tab');
    if (i < 0) return;
    isDetached = true;
    if (i + 1 < args.length) {
      mode = DrawerMode.values.firstWhere(
        (m) => m.name == args[i + 1],
        orElse: () => DrawerMode.viewer,
      );
    }
    if (i + 2 < args.length) identityId = int.tryParse(args[i + 2]) ?? 0;
    if (i + 3 < args.length) route = args[i + 3];
  }
}
