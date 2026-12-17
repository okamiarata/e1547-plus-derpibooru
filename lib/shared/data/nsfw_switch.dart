import 'package:flutter/foundation.dart';

/// The global NSFW switch, mirrored for code that cannot reach
/// `Settings` through the widget tree (the post filter, feed
/// stream). `Settings.hideNsfwPublished` is the stored setting
/// (true = NSFW off/hidden); it syncs this notifier on creation
/// and on every change. This is a temporary filter only: it
/// never touches the user's permanent per-source denylist,
/// accounts or chosen site filters, and turning NSFW back on
/// restores the content as it was.
final ValueNotifier<bool> nsfwHiddenSwitch = ValueNotifier<bool>(false);

/// The global AI switch, mirrored the same way: true means AI
/// is off/hidden (`Settings.aiEnabled == false`).
final ValueNotifier<bool> aiHiddenSwitch = ValueNotifier<bool>(false);

/// Turns the global NSFW switch on (local setting only), set
/// by Settings so gate dialogs can offer Activate.
void Function()? enableNsfwContent;

/// §359: collapsed menu rail, mirrored the same way.
/// `Settings.drawerCollapsed` is the stored setting; when
/// true the menu stays as an icon-only rail beside the
/// content instead of only opening as a full drawer.
final ValueNotifier<bool> drawerCollapsedSwitch = ValueNotifier<bool>(false);

/// Sets the stored collapsed-menu setting, assigned by
/// Settings so shared chrome can toggle it.
void Function(bool collapsed)? setDrawerCollapsed;

/// §373: transient expanded form of the SAME collapsed menu.
/// The rail hamburger unrolls the one menu inline to full
/// width (content adapts beside it); closing returns it to
/// the rail. There is never a second overlay drawer beside
/// the rail. Only meaningful while [drawerCollapsedSwitch].
final ValueNotifier<bool> drawerExpandedSwitch = ValueNotifier<bool>(false);

/// §393: split view (two modes side by side on desktop /
/// large tablets), mirrored the same way.
/// `Settings.splitViewEnabled` is the stored setting; the
/// layout itself only engages at large widths.
final ValueNotifier<bool> splitViewSwitch = ValueNotifier<bool>(false);

/// Sets the stored split-view setting, assigned by Settings
/// so shared chrome (the menu tile) can toggle it.
void Function(bool enabled)? setSplitViewEnabled;

/// §630: desktop pin for the collapsed menu. When true,
/// hover never unrolls it — only the hamburger, like
/// Android. Persisted in Settings.drawerHoverPinned.
final ValueNotifier<bool> drawerHoverPinnedSwitch = ValueNotifier<bool>(false);

void Function(bool pinned)? setDrawerHoverPinned;
