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
