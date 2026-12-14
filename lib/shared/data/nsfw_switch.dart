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
