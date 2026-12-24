import 'package:e1547/shared/widget/click_activator.dart';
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

  /// §707: Manga/Series is a complete Gallery variant:
  /// official publishers, manga/comic servers and own
  /// Nextcloud/WebDAV series, separate from community
  /// Gallery sources.
  manga,

  /// The creator tools: commissions, artworks, requests, projects,
  /// references, finished work, submit and journal.
  creator,

  /// The character gallery: OCs, fursonas and ponysonas.
  characters,

  /// Subscribed feeds: items from the user's feeds, and search
  /// within them plus the wikis (see `FeedsPage` and
  /// `FeedsSearchPage`).
  feeds,

  /// §369: Music, Video, Radio and Podcasts categories,
  /// with Favourites, playback History and Watch Later.
  multimedia,

  /// §707: Streaming is a complete Multimedia variant,
  /// with its own Home, drawer sections and sources.
  streaming;

  /// The filled icon shown when this mode is active.
  IconData get icon => switch (this) {
    DrawerMode.viewer => Icons.image,
    DrawerMode.manga => Icons.menu_book,
    DrawerMode.creator => Icons.brush,
    DrawerMode.characters => Icons.pets,
    DrawerMode.feeds => Icons.rss_feed,
    DrawerMode.multimedia => Icons.library_music,
    DrawerMode.streaming => Icons.live_tv,
  };

  /// The outlined icon shown when this mode is inactive.
  IconData get outlinedIcon => switch (this) {
    DrawerMode.viewer => Icons.image_outlined,
    DrawerMode.manga => Icons.menu_book_outlined,
    DrawerMode.creator => Icons.brush_outlined,
    DrawerMode.characters => Icons.pets_outlined,
    DrawerMode.feeds => Icons.rss_feed_outlined,
    DrawerMode.multimedia => Icons.library_music_outlined,
    DrawerMode.streaming => Icons.live_tv_outlined,
  };

  /// The tooltip / label for the mode switcher.
  /// §383: mode homes are titled with the mode name
  /// plus Home (Creator Home, Fiction Home,
  /// Multimedia Home); Gallery/Feeds are exempt.
  String get homeTitle => '$label Home';

  String get label => switch (this) {
    DrawerMode.viewer => 'Gallery',
    DrawerMode.manga => 'Manga / Series',
    DrawerMode.creator => 'Creator',
    DrawerMode.characters => 'Fiction',
    DrawerMode.feeds => 'Feeds',
    DrawerMode.multimedia => 'Multimedia',
    DrawerMode.streaming => 'Streaming',
  };

  /// §707: Multimedia and Streaming share one mode
  /// button; tapping it lets the user choose the variant.
  bool get isMultimediaVariant =>
      this == DrawerMode.multimedia || this == DrawerMode.streaming;

  /// §707: Gallery (community) and Manga/Series
  /// (publishers/series) share one mode button.
  bool get isGalleryVariant =>
      this == DrawerMode.viewer || this == DrawerMode.manga;

  bool sharesModeButtonWith(DrawerMode other) =>
      (isGalleryVariant && other.isGalleryVariant) ||
      (isMultimediaVariant && other.isMultimediaVariant);

  String get variantSubtitle => switch (this) {
    DrawerMode.viewer => 'Community galleries and artists',
    DrawerMode.manga =>
      'Official publishers, manga, comics and your series servers',
    DrawerMode.streaming => 'Live, anime, hentai and streaming sources',
    DrawerMode.multimedia => 'Music, video, radio and podcasts',
    _ => label,
  };
}

/// §707: enabled variants behind the shared
/// Multimedia/Streaming mode button, in switcher order.
List<DrawerMode> multimediaVariantChoices(List<DrawerMode> enabled) => [
  for (final DrawerMode mode in enabled)
    if (mode.isMultimediaVariant) mode,
];

List<DrawerMode> galleryVariantChoices(List<DrawerMode> enabled) => [
  for (final DrawerMode mode in enabled)
    if (mode.isGalleryVariant) mode,
];

List<DrawerMode> drawerVariantChoices(
  DrawerMode mode,
  List<DrawerMode> enabled,
) => [
  for (final DrawerMode candidate in enabled)
    if (candidate.sharesModeButtonWith(mode)) candidate,
];

/// §707: switcher entries with Multimedia+Streaming
/// collapsed into the first enabled variant's button.
/// The other variant is chosen from that button, so the
/// rail/header does not grow another mode icon.
List<DrawerMode> drawerModeSwitcherEntries(List<DrawerMode> enabled) {
  final List<DrawerMode> entries = [];
  bool galleryShown = false;
  bool multimediaShown = false;
  for (final DrawerMode mode in enabled) {
    if (mode.isGalleryVariant) {
      if (galleryShown) continue;
      galleryShown = true;
    }
    if (mode.isMultimediaVariant) {
      if (multimediaShown) continue;
      multimediaShown = true;
    }
    entries.add(mode);
  }
  return entries;
}

/// §707: choose Multimedia or Streaming from their
/// shared mode button. Returns null when dismissed.
Future<DrawerMode?> showDrawerVariantChooser(
  BuildContext context,
  List<DrawerMode> enabled, {
  required DrawerMode current,
}) {
  final List<DrawerMode> choices = drawerVariantChoices(current, enabled);
  if (choices.length < 2) {
    return Future<DrawerMode?>.value(choices.firstOrNull);
  }
  return showModalBottomSheet<DrawerMode>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final DrawerMode mode in choices)
            // §949: the sheet's own drag recognizer can
            // swallow a micro-moving mouse click the
            // same way the tab/mode draggables did —
            // pointer-up activation pops the choice
            // regardless; the guard keeps one pop.
            Builder(
              builder: (context) {
                final ClickActivationGuard guard = ClickActivationGuard();
                void pick() {
                  if (guard.tryRun()) {
                    Navigator.of(sheetContext).pop(mode);
                  }
                }

                return PointerClickActivator(
                  onActivate: pick,
                  child: ListTile(
                    leading: Icon(mode.icon),
                    title: Text(mode.label),
                    subtitle: Text(mode.variantSubtitle),
                    trailing: mode == current ? const Icon(Icons.check) : null,
                    onTap: pick,
                  ),
                );
              },
            ),
        ],
      ),
    ),
  );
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
    this.hasInlineMenu = false,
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

  /// §740: a workspace tab is a full-screen panel like the
  /// primary tab, so it carries the one inline menu (rail
  /// when collapsed) instead of the split panel's overlay
  /// drawer. Only meaningful with [isSecondaryPanel].
  final bool hasInlineMenu;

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
      hasInlineMenu != oldWidget.hasInlineMenu ||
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

/// Back-compatible §707 name.
Future<DrawerMode?> showMultimediaVariantChooser(
  BuildContext context,
  List<DrawerMode> enabled, {
  required DrawerMode current,
}) => showDrawerVariantChooser(context, enabled, current: current);
