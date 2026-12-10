import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:flutter/foundation.dart';
import 'package:notified_preferences/notified_preferences.dart';

class Settings extends NotifiedSettings {
  Settings(super.preferences) {
    // Mirror the NSFW switch for code without widget-tree
    // access to Settings (post filter, feed stream): the
    // temporary NSFW-off blacklist follows it live, and cached
    // lists invalidate on toggle.
    void syncNsfwSwitch() => nsfwHiddenSwitch.value = hideNsfwPublished.value;
    hideNsfwPublished.addListener(syncNsfwSwitch);
    syncNsfwSwitch();
    void syncAiSwitch() => aiHiddenSwitch.value = !aiEnabled.value;
    aiEnabled.addListener(syncAiSwitch);
    syncAiSwitch();
    ContentMarks.instance.load();
    enableNsfwContent = () => hideNsfwPublished.value = false;
  }

  static Future<Settings> getInstance() async =>
      Settings(await SharedPreferences.getInstance());

  late final ValueNotifier<int> identity = createSetting(
    key: 'identity',
    initialValue: 1,
  );

  late final ValueNotifier<bool> onboardingSeen = createSetting<bool>(
    key: 'onboardingSeen',
    initialValue: false,
  );

  late final ValueNotifier<AppTheme> theme = createEnumSetting(
    key: 'theme',
    initialValue: AppTheme.values.first,
    values: AppTheme.values,
  );

  /// Which drawer mode is shown (viewer / creator / characters /
  /// feeds). Stored by enum name, so adding modes later never moves
  /// a saved value. Modes change the drawer menu and which page
  /// the `/` (Home) and `/search` routes open; they never change
  /// the active source.
  late final ValueNotifier<DrawerMode> drawerMode = createEnumSetting(
    key: 'drawerMode',
    initialValue: DrawerMode.viewer,
    values: DrawerMode.values,
  );
  late final ValueNotifier<Handedness> handedness = createEnumSetting(
    key: 'handedness',
    initialValue: Handedness.right,
    values: Handedness.values,
  );

  late final ValueNotifier<int> tileSize = createSetting(
    key: 'tileSize',
    initialValue: 200,
  );

  /// How the Feeds page shows its items: list rows or a grid of
  /// cards with the item image. Stored by enum name, so adding
  /// layouts later never moves a saved value.
  late final ValueNotifier<FeedLayout> feedLayout = createEnumSetting(
    key: 'feedLayout',
    initialValue: FeedLayout.list,
    values: FeedLayout.values,
  );

  /// Identity ids (as strings) pinned to the top of the source
  /// switcher menu. Kept here, not on the identity itself, so
  /// pinning needs no database change; an id left behind by a
  /// removed identity is simply ignored.
  late final ValueNotifier<List<String>> pinnedIdentities =
      createSetting<List<String>>(
        key: 'pinnedIdentities',
        initialValue: const [],
      );

  /// User-created Feed/Creator categories (encoded definitions with
  /// label + picked/imported icon). The registry lets an empty
  /// category persist in selectors and the drawer; assignments also
  /// store the same encoded value in their existing text column.
  late final ValueNotifier<List<String>> customFeedCategories =
      createSetting<List<String>>(
        key: 'customFeedCategories',
        initialValue: const [],
      );
  late final ValueNotifier<List<String>> customCreatorCategories =
      createSetting<List<String>>(
        key: 'customCreatorCategories',
        initialValue: const [],
      );
  late final ValueNotifier<GridQuilt> quilt = createEnumSetting(
    key: 'quilt',
    initialValue: GridQuilt.square,
    values: GridQuilt.values,
  );

  /// Hide NSFW-flagged works on the creator portfolio pages
  /// (Commissions / Artworks / Art Trades / Fan Arts). There is
  /// no app-wide NSFW switch to reuse: the only existing
  /// content hiding is the per-identity tag denylist
  /// (`Traits.denylist`, matched by `PostFilter` — a user can
  /// blacklist `rating:e` / `rating:q` per source, but that is
  /// per-source, needs the tag syntax, and never covers manual
  /// entries), so this is a new global setting for the portfolio
  /// only — creator mode doubles as a portable portfolio to show
  /// clients, and NSFW work must hide in one switch. Default
  /// off: NSFW works show until the user turns this on.
  late final ValueNotifier<bool> hideNsfwPublished = createSetting(
    key: 'hideNsfwPublished',
    initialValue: false,
  );

  /// Global AI sources/tags switch (Okami 2026-12-08): off
  /// hides AI sources (blep.art/Tantabus) and applies the AI
  /// tag blacklist; accounts/data are kept.
  late final ValueNotifier<bool> aiEnabled = createSetting(
    key: 'aiEnabled',
    initialValue: true,
  );

  /// True after Skip in initial setup: no source selected, so
  /// source-dependent screens show the shared empty state
  /// instead of the default e926 identity.
  /// Enable custom hosts switch in Sources (not Dev Tools).
  late final ValueNotifier<bool> customHostsEnabled = createSetting(
    key: 'customHostsEnabled',
    initialValue: true,
  );

  late final ValueNotifier<bool> noSourceSelected = createSetting(
    key: 'noSourceSelected',
    initialValue: false,
  );

  /// Philomena Hot window (Okami, 2026-12-09): number+unit
  /// for `first_seen_at.gt:<n> <unit> ago`, default 30 years.
  late final ValueNotifier<int> hotWindowNumber = createSetting(
    key: 'hotWindowNumber',
    initialValue: 30,
  );
  late final ValueNotifier<String> hotWindowUnit = createSetting(
    key: 'hotWindowUnit',
    initialValue: 'years',
  );

  late final ValueNotifier<bool> filterUnseenFollows = createSetting(
    key: 'filterUnseenFollows',
    initialValue: false,
  );
  late final ValueNotifier<bool> showPostInfo = createSetting<bool>(
    key: 'showPostInfo',
    initialValue: false,
  );
  late final ValueNotifier<bool> upvoteFavs = createSetting<bool>(
    key: 'upvoteFavs',
    initialValue: false,
  );
  late final ValueNotifier<bool> swipeToClose = createSetting<bool>(
    key: 'swipeToClose',
    initialValue: true,
  );
  late final ValueNotifier<String?> downloadPath = createSetting<String?>(
    key: 'downloadPath',
    initialValue: null,
  );
  late final ValueNotifier<bool> muteVideos = createSetting<bool>(
    key: 'muteVideos',
    initialValue: true,
  );
  late final ValueNotifier<VideoResolution> videoResolution = createEnumSetting(
    key: 'videoResolution',
    initialValue: VideoResolution.source,
    values: VideoResolution.values,
  );

  late final ValueNotifier<bool> secureDisplay = createSetting<bool>(
    key: 'secureDisplay',
    initialValue: false,
  );
  late final ValueNotifier<bool> incognitoKeyboard = createSetting<bool>(
    key: 'incognitoKeyboard',
    initialValue: false,
  );
  late final ValueNotifier<String?> appPin = createSetting(
    key: 'appPin',
    initialValue: null,
  );
  late final ValueNotifier<bool> biometricAuth = createSetting<bool>(
    key: 'biometricAuth',
    initialValue: false,
  );

  late final ValueNotifier<bool> showBeta = createSetting<bool>(
    key: 'showBeta',
    initialValue: false,
  );
  late final ValueNotifier<bool> verboseLogs = createSetting<bool>(
    key: 'verboseLogs',
    initialValue: false,
  );

  late final ValueNotifier<bool> showDev = createSetting<bool>(
    key: 'showDev',
    initialValue: false,
  );
}
