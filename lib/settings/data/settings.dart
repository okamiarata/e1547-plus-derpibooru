import 'package:e1547/app/app.dart';
import 'package:e1547/post/data/local_bookmarks.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'dart:convert';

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
    void syncMangaDexLanguage() =>
        mangaDexAppLanguage.value = normalizedInterfaceLanguage;
    interfaceLanguage.addListener(syncMangaDexLanguage);
    syncMangaDexLanguage();
    void syncAiSwitch() => aiHiddenSwitch.value = !aiEnabled.value;
    aiEnabled.addListener(syncAiSwitch);
    syncAiSwitch();
    ContentMarks.instance.load();
    LocalPostBookmarks.instance.load();
    JsonGallerySpecs.instance.load();
    JsonSourceSpecs.instance.load();
    enableNsfwContent = () => hideNsfwPublished.value = false;
    void syncDrawerCollapsed() =>
        drawerCollapsedSwitch.value = drawerCollapsed.value;
    drawerCollapsed.addListener(syncDrawerCollapsed);
    syncDrawerCollapsed();
    setDrawerCollapsed = (collapsed) => drawerCollapsed.value = collapsed;
    void syncDrawerHoverPinned() =>
        drawerHoverPinnedSwitch.value = drawerHoverPinned.value;
    drawerHoverPinned.addListener(syncDrawerHoverPinned);
    syncDrawerHoverPinned();
    setDrawerHoverPinned = (pinned) => drawerHoverPinned.value = pinned;
    void syncSplitView() => splitViewSwitch.value = splitViewEnabled.value;
    splitViewEnabled.addListener(syncSplitView);
    syncSplitView();
    setSplitViewEnabled = (enabled) => splitViewEnabled.value = enabled;
    void syncAppearance() {
      displayAppName.value = effectiveAppName(customAppName.value);
      displayAppIcon.value = AppIconChoice.fromName(appIconChoice.value);
      displayAppIconPath.value = customAppIconPath.value;
    }

    customAppName.addListener(syncAppearance);
    appIconChoice.addListener(syncAppearance);
    customAppIconPath.addListener(syncAppearance);
    syncAppearance();
    // Task 13: the current mode must always be an enabled one,
    // however the disabled set changed (Settings switch, restored
    // preferences, ...). Enforcing it here, once, keeps the
    // drawer switcher and the mode routes from ever landing on a
    // mode the user turned off.
    disabledDrawerModes.addListener(_ensureActiveDrawerModeEnabled);
    _ensureActiveDrawerModeEnabled();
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

  /// §468: last named section route, restored on reopen
  /// after a clean close (see last_screen.dart).
  late final ValueNotifier<String> lastScreenRoute = createSetting<String>(
    key: 'lastScreenRoute',
    initialValue: '',
  );

  /// §468: false while a session runs; true only when it
  /// backgrounds/detaches normally. An error close or crash
  /// leaves it false, so the next launch starts Home.
  late final ValueNotifier<bool> sessionEndedCleanly = createSetting<bool>(
    key: 'sessionEndedCleanly',
    initialValue: true,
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
  /// §359: collapse the menu to an icon-only rail beside
  /// the content (no text), persistent across restarts.
  /// Expanding returns to the full drawer; the ☰ button
  /// always opens the full drawer either way.
  late final ValueNotifier<bool> drawerCollapsed = createSetting<bool>(
    key: 'drawerCollapsed',
    initialValue: false,
  );

  /// §630: pin the collapsed menu against hover unroll
  /// on desktop (hamburger only, like Android).
  late final ValueNotifier<bool> drawerHoverPinned = createSetting<bool>(
    key: 'drawerHoverPinned',
    initialValue: false,
  );

  late final ValueNotifier<DrawerMode> drawerMode = createEnumSetting(
    key: 'drawerMode',
    initialValue: DrawerMode.viewer,
    values: DrawerMode.values,
  );

  /// §393: split view — two modes open at the same time in
  /// independent panels. Only engages on desktop / large
  /// tablets (large width); on smaller widths the setting
  /// stays saved but the single panel shows as before.
  late final ValueNotifier<bool> splitViewEnabled = createSetting<bool>(
    key: 'splitViewEnabled',
    initialValue: false,
  );

  /// §393: the secondary panel's mode. [effectiveSplitViewMode]
  /// resolves it against the enabled set. §394: it may be
  /// the SAME mode as the primary panel when the secondary
  /// panel runs on another source ([splitViewIdentity]).
  late final ValueNotifier<DrawerMode> splitViewMode = createEnumSetting(
    key: 'splitViewMode',
    initialValue: DrawerMode.creator,
    values: DrawerMode.values,
  );

  /// §394: the secondary panel's source (identity id) when
  /// it shows the same mode as the primary panel on another
  /// source. 0 = share the primary panel's source. The
  /// secondary panel gets its own identity/traits/client
  /// providers for this source, so switching source in one
  /// panel never moves the other.
  late final ValueNotifier<int> splitViewIdentity = createSetting<int>(
    key: 'splitViewIdentity',
    initialValue: 0,
  );

  /// §393: primary panel share of the split width (the
  /// draggable divider), clamped by the layout.
  late final ValueNotifier<double> splitViewRatio = createSetting<double>(
    key: 'splitViewRatio',
    initialValue: 0.5,
  );

  /// §393: split orientation chosen by the user: 'vertical'
  /// panels side by side (vertical divider) or 'horizontal'
  /// panels stacked (horizontal divider).
  late final ValueNotifier<String> splitViewOrientation = createSetting<String>(
    key: 'splitViewOrientation',
    initialValue: 'vertical',
  );

  bool get splitViewHorizontal => splitViewOrientation.value == 'horizontal';

  /// §614: panels swapped (secondary first). Each panel
  /// keeps its mode/source/navigation and its divider
  /// share; only the order inverts.
  late final ValueNotifier<bool> splitViewSwapped = createSetting<bool>(
    key: 'splitViewSwapped',
    initialValue: false,
  );

  /// §609: extra workspace tabs (desktop / large tablet).
  /// JSON list of {mode, identity, route}; the first tab is
  /// always the primary app (drawerMode + identity), each
  /// extra tab keeps its own mode, source/account and
  /// navigation stack. [activeWorkspaceTab] 0 = primary.
  late final ValueNotifier<String> workspaceTabs = createSetting<String>(
    key: 'workspaceTabs',
    initialValue: '[]',
  );

  late final ValueNotifier<int> activeWorkspaceTab = createSetting<int>(
    key: 'activeWorkspaceTab',
    initialValue: 0,
  );

  List<WorkspaceTabSpec> get workspaceTabSpecs =>
      WorkspaceTabSpec.decodeList(workspaceTabs.value);

  set workspaceTabSpecs(List<WorkspaceTabSpec> specs) =>
      workspaceTabs.value = WorkspaceTabSpec.encodeList(specs);

  DrawerMode get effectiveSplitViewMode {
    final List<DrawerMode> enabled = enabledDrawerModes;
    final DrawerMode wanted = splitViewMode.value;
    // §394: the same mode as the primary panel is allowed
    // (on another source); only a disabled mode falls back.
    if (enabled.contains(wanted)) return wanted;
    for (final DrawerMode mode in enabled) {
      if (mode != drawerMode.value) return mode;
    }
    return enabled.isEmpty ? wanted : enabled.first;
  }

  /// Task 13: drawer modes the user turned off in Settings, by
  /// enum name. Stored as the disabled set (not the enabled one)
  /// so every mode is enabled by default and a mode added in a
  /// later version starts enabled too. Disabled modes disappear
  /// from the drawer switcher; the global viewers (image, video
  /// and reading viewers) are not modes and can never be turned
  /// off. At least one mode always stays enabled: disabling the
  /// last enabled mode is refused, and disabling the current
  /// mode falls back to the first enabled one in
  /// [orderedDrawerModes] order.
  late final ValueNotifier<List<String>> disabledDrawerModes =
      createSetting<List<String>>(
        key: 'disabledDrawerModes',
        initialValue: const [],
      );

  /// Task 13: the user's drawer-mode order, by enum name, set by
  /// dragging the mode rows in Settings (the same drag-handle
  /// interaction as the Journal blocks). Unknown names are
  /// ignored and modes missing from a saved order (added in a
  /// later version) are appended in enum order, so the result
  /// always contains every mode exactly once.
  late final ValueNotifier<List<String>> drawerModeOrder =
      createSetting<List<String>>(
        key: 'drawerModeOrder',
        initialValue: const [],
      );

  /// Every drawer mode, in the user's saved order.
  List<DrawerMode> get orderedDrawerModes {
    final List<DrawerMode> ordered = [];
    for (final String name in drawerModeOrder.value) {
      for (final DrawerMode mode in DrawerMode.values) {
        if (mode.name == name && !ordered.contains(mode)) {
          ordered.add(mode);
        }
      }
    }
    for (final DrawerMode mode in DrawerMode.values) {
      if (!ordered.contains(mode)) ordered.add(mode);
    }
    return ordered;
  }

  bool isDrawerModeEnabled(DrawerMode mode) =>
      !disabledDrawerModes.value.contains(mode.name);

  /// The enabled drawer modes, in the user's saved order: what
  /// the drawer switcher shows.
  List<DrawerMode> get enabledDrawerModes =>
      orderedDrawerModes.where(isDrawerModeEnabled).toList();

  /// Turns [mode] on or off. Returns false (changing nothing)
  /// when asked to disable the last enabled mode. Disabling the
  /// current mode moves [drawerMode] to the first remaining
  /// enabled mode in the user's order.
  bool setDrawerModeEnabled(DrawerMode mode, bool enabled) {
    final Set<String> disabled = disabledDrawerModes.value.toSet();
    if (enabled) {
      if (!disabled.remove(mode.name)) return true;
    } else {
      if (enabledDrawerModes.length <= 1 && isDrawerModeEnabled(mode)) {
        return false;
      }
      if (!disabled.add(mode.name)) return true;
    }
    // The constructor listener applies the current-mode fallback.
    disabledDrawerModes.value = disabled.toList();
    return true;
  }

  /// Moves the mode at [oldIndex] to [newIndex] in the user's
  /// order, with the indices the reorderable list reports
  /// (newIndex already adjusted for the removed item),
  /// exactly like reordering Journal blocks. The full order is
  /// persisted, so it survives restarts.
  void reorderDrawerModes(int oldIndex, int newIndex) {
    final List<DrawerMode> ordered = orderedDrawerModes;
    if (oldIndex < 0 || oldIndex >= ordered.length) return;
    final DrawerMode mode = ordered.removeAt(oldIndex);
    ordered.insert(newIndex.clamp(0, ordered.length), mode);
    drawerModeOrder.value = ordered.map((mode) => mode.name).toList();
  }

  void _ensureActiveDrawerModeEnabled() {
    final List<DrawerMode> enabled = enabledDrawerModes;
    if (enabled.isEmpty) {
      // A saved set with every mode off (corrupt or hand-edited
      // preferences) would strand the drawer: turn them all
      // back on. Setting the value re-enters this listener with
      // a non-empty enabled list, so it terminates.
      disabledDrawerModes.value = const [];
      return;
    }
    if (!enabled.contains(drawerMode.value)) {
      drawerMode.value = enabled.first;
    }
  }

  /// §362 custom themes (JSON specs), selected custom theme
  /// by name (empty = built-in [theme]), custom visible app
  /// name and launcher/in-app icon choice. Package, data and
  /// deep links never change.
  late final ValueNotifier<List<String>> customThemes =
      createSetting<List<String>>(key: 'customThemes', initialValue: const []);
  late final ValueNotifier<String> selectedCustomTheme = createSetting<String>(
    key: 'selectedCustomTheme',
    initialValue: '',
  );
  late final ValueNotifier<String> customAppName = createSetting<String>(
    key: 'customAppName',
    initialValue: '',
  );
  late final ValueNotifier<String> appIconChoice = createSetting<String>(
    key: 'appIconChoice',
    initialValue: 'default',
  );
  late final ValueNotifier<String> customAppIconPath = createSetting<String>(
    key: 'customAppIconPath',
    initialValue: '',
  );

  List<CustomThemeSpec> get customThemeSpecs => [
    for (final String encoded in customThemes.value)
      if (CustomThemeSpec.tryDecode(encoded) case final spec?) spec,
  ];

  CustomThemeSpec? get activeCustomTheme {
    for (final CustomThemeSpec spec in customThemeSpecs) {
      if (spec.name == selectedCustomTheme.value) return spec;
    }
    return null;
  }

  void saveCustomTheme(CustomThemeSpec spec, {bool select = true}) {
    final List<String> themes = [
      for (final CustomThemeSpec old in customThemeSpecs)
        if (old.name != spec.name) old.encode(),
      spec.encode(),
    ];
    customThemes.value = themes;
    if (select) selectedCustomTheme.value = spec.name;
  }

  void deleteCustomTheme(String name) {
    customThemes.value = [
      for (final CustomThemeSpec old in customThemeSpecs)
        if (old.name != name) old.encode(),
    ];
    if (selectedCustomTheme.value == name) selectedCustomTheme.value = '';
  }

  late final ValueNotifier<Handedness> handedness = createEnumSetting(
    key: 'handedness',
    initialValue: Handedness.right,
    values: Handedness.values,
  );

  late final ValueNotifier<int> tileSize = createSetting(
    key: 'tileSize',
    initialValue: 200,
  );

  /// §961: exact grid column count per drawer mode on
  /// this device, encoded `mode=count`. Missing/0 is
  /// Auto (the responsive tile-size layout); 1–8 is the
  /// exact count Okami picked in the Posts menu.
  late final ValueNotifier<List<String>> gridColumnsByMode =
      createSetting<List<String>>(
        key: 'gridColumnsByMode',
        initialValue: const [],
      );

  int gridColumnsFor(DrawerMode mode) {
    for (final String entry in gridColumnsByMode.value) {
      final List<String> parts = entry.split('=');
      if (parts.length == 2 && parts.first == mode.name) {
        return (int.tryParse(parts.last) ?? 0).clamp(0, 8);
      }
    }
    return 0;
  }

  void setGridColumnsFor(DrawerMode mode, int columns) {
    final int value = columns.clamp(0, 8);
    gridColumnsByMode.value = [
      for (final String entry in gridColumnsByMode.value)
        if (!entry.startsWith('${mode.name}=')) entry,
      if (value > 0) '${mode.name}=$value',
    ];
  }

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

  /// §273: Pin at top / unpin one source identity. Pinned
  /// sources live in their own Pinned section above the
  /// categories, in pin order.
  bool isIdentityPinned(int id) =>
      pinnedIdentities.value.contains(id.toString());

  /// §674: Multimedia source ids pinned as shortcuts on
  /// Multimedia Home and their section (At a glance
  /// cards). Same pattern as pinnedIdentities.
  late final ValueNotifier<List<String>> pinnedMultimediaSources =
      createSetting<List<String>>(
        key: 'pinnedMultimediaSources',
        initialValue: const [],
      );

  // Encoded 'id|category|name' so the Multimedia menu
  // can show the shortcut without a database read.
  bool isMultimediaSourcePinned(int? id) =>
      id != null &&
      pinnedMultimediaSources.value.any(
        (pin) => pin.split('|').first == id.toString(),
      );

  void toggleMultimediaSourcePinned(
    int id, {
    String name = '',
    String category = '',
  }) {
    final List<String> pins = List.of(pinnedMultimediaSources.value);
    final int existing = pins.indexWhere(
      (pin) => pin.split('|').first == id.toString(),
    );
    if (existing >= 0) {
      pins.removeAt(existing);
    } else {
      pins.add('$id|$category|${name.replaceAll('|', ' ')}');
    }
    pinnedMultimediaSources.value = pins;
  }

  /// §674: Streaming entries liked in-app (sanitized
  /// origin URL). Origin sync only where a verified
  /// route exists (YouTube OAuth rate); otherwise this
  /// local heart never pretends to be a source like.
  late final ValueNotifier<List<String>> likedStreamingEntries =
      createSetting<List<String>>(
        key: 'likedStreamingEntries',
        initialValue: const [],
      );

  /// §706: local anime/hentai watch status rows
  /// (`statusName|host|sanitizedUrl`). Local only —
  /// no source sync is faked; Anikoto Library and
  /// Hentai Haven favourites sync where verified.
  late final ValueNotifier<List<String>> seriesWatchStatuses =
      createSetting<List<String>>(
        key: 'seriesWatchStatuses',
        initialValue: const [],
      );

  /// §748: local Streaming playlist folders
  /// (`host|name`), guest-usable; AniPM Folders sync
  /// to the account on sign-in where defined, never
  /// faked meanwhile.
  late final ValueNotifier<List<String>> streamingLocalPlaylists =
      createSetting<List<String>>(
        key: 'streamingLocalPlaylists',
        initialValue: const [],
      );

  /// §714: guest MangaDex Library rows
  /// (`statusName|mangaId`). Usable signed out; on
  /// sign-in they upload to the account and clear.
  late final ValueNotifier<List<String>> mangaLibraryLocalStatuses =
      createSetting<List<String>>(
        key: 'mangaLibraryLocalStatuses',
        initialValue: const [],
      );

  /// §714: ToonKotsu Library rows
  /// (`statusName|code|liked|title|cover`), local
  /// until an account route is verified.
  late final ValueNotifier<List<String>> toonkotsuLibraryLocalStatuses =
      createSetting<List<String>>(
        key: 'toonkotsuLibraryLocalStatuses',
        initialValue: const [],
      );

  /// §1121: local reading-status rows for Manga
  /// sources with no verified account Library route,
  /// keyed by source host. Never synced or faked.
  late final ValueNotifier<List<String>> mangaSourceLocalStatuses =
      createSetting<List<String>>(
        key: 'mangaSourceLocalStatuses',
        initialValue: const [],
      );

  /// §710: last Streaming source opened, encoded
  /// `id|kind|name` (never a secret or URL), so the
  /// side menu shows that source family's sections
  /// (Live / anime-hentai / video) in the drawer
  /// instead of chips above the listing (Okami
  /// 2026-12-18 23:50 CST).
  late final ValueNotifier<String> activeStreamingSource =
      createSetting<String>(key: 'activeStreamingSource', initialValue: '');

  void toggleIdentityPinned(int id) {
    final List<String> pins = List.of(pinnedIdentities.value);
    final String key = id.toString();
    if (pins.contains(key)) {
      pins.remove(key);
    } else {
      pins.add(key);
    }
    pinnedIdentities.value = pins;
  }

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

  /// §650: clean post tiles — hide the new post design's
  /// text and buttons (title/artist strip with + / ⋮,
  /// like/bookmark/type bubbles) leaving only the image.
  /// Toggled from the Posts menu (Blacklist/Tags drawer),
  /// persistent; turning it off restores the full design.
  late final ValueNotifier<bool> cleanPostTiles = createSetting(
    key: 'cleanPostTiles',
    initialValue: false,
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
  // §496 (Okami 2026-12-15): Multimedia plays unmuted
  // by default; muting stays a choice in Settings / the
  // volume button, never the starting state.
  late final ValueNotifier<bool> muteVideos = createSetting<bool>(
    key: 'muteVideos',
    initialValue: false,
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

  /// Task 11 notifications: opt-in, off by default. Permission
  /// is only requested when the user turns this on.
  late final ValueNotifier<bool> notificationsEnabled = createSetting<bool>(
    key: 'notificationsEnabled',
    initialValue: false,
  );

  /// §379 Large Notification: expanded, with the notified
  /// content's own image (task/event hover, feed image, newest
  /// tag/pool/artist post) — never a manually chosen image.
  late final ValueNotifier<bool> notificationLarge = createSetting<bool>(
    key: 'notificationLarge',
    initialValue: false,
  );

  /// Custom notification audio file (Android; '' = default).
  late final ValueNotifier<String> notificationSoundPath =
      createSetting<String>(key: 'notificationSoundPath', initialValue: '');

  late final ValueNotifier<bool> showDev = createSetting<bool>(
    key: 'showDev',
    initialValue: false,
  );

  /// §378: Dev Tools in Settings are opt-in (not everyone
  /// uses them), off by default. Turning this off only hides
  /// the Settings section: saved specs and Dev Tools sources
  /// keep working and are never deleted or disabled.
  late final ValueNotifier<bool> devToolsEnabled = createSetting<bool>(
    key: 'devToolsEnabled',
    initialValue: false,
  );

  /// Task 14: interface language, 'en' or 'es'. There is no
  /// app-wide string catalog yet (app texts are hardcoded), so
  /// this honestly drives only what has real localization
  /// behind it: the Material/Cupertino/relative-time delegates
  /// through the app locale, plus the Settings language
  /// and Dev Tools strings. It must not promise a full
  /// translation until a catalog exists.
  late final ValueNotifier<String> interfaceLanguage = createSetting<String>(
    key: 'interfaceLanguage',
    initialValue: 'en',
  );

  /// The stored language, normalized: anything that is not
  /// 'es' reads as 'en', so a corrupt or future value can
  /// never strand the app in an unsupported locale.
  String get normalizedInterfaceLanguage =>
      interfaceLanguage.value == 'es' ? 'es' : 'en';

  /// §207: the user's own FuzzySearch API key for reverse
  /// image search ('' = none). The API has no guest search
  /// and the app embeds no key; this stays on the device and
  /// is sent only to api.fuzzysearch.net.
  late final ValueNotifier<String> fuzzySearchApiKey = createSetting<String>(
    key: 'fuzzySearchApiKey',
    initialValue: '',
  );
}

/// §609: one extra workspace tab's persisted state: its
/// mode, its exact source/account (identity id, 0 = share
/// primary at open time) and its starting section route.
/// The live navigation stack is kept in memory per tab.
/// §1080: route of the browser-style new tab page.
const String newTabRoute = '/new-tab';

@immutable
class WorkspaceTabSpec {
  const WorkspaceTabSpec({
    required this.mode,
    this.identityId = 0,
    this.route = '/',
  });

  final DrawerMode mode;
  final int identityId;
  final String route;

  /// §1080: still on the browser-style new tab page;
  /// its chip says «New tab» until it navigates away.
  bool get isNewTab => route == newTabRoute;

  WorkspaceTabSpec copyWith({
    DrawerMode? mode,
    int? identityId,
    String? route,
  }) => WorkspaceTabSpec(
    mode: mode ?? this.mode,
    identityId: identityId ?? this.identityId,
    route: route ?? this.route,
  );

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'identity': identityId,
    'route': route,
  };

  static WorkspaceTabSpec? fromJson(Object? json) {
    if (json is! Map) return null;
    final DrawerMode mode = DrawerMode.values.firstWhere(
      (m) => m.name == json['mode'],
      orElse: () => DrawerMode.viewer,
    );
    return WorkspaceTabSpec(
      mode: mode,
      identityId: (json['identity'] as num?)?.toInt() ?? 0,
      route: json['route'] as String? ?? '/',
    );
  }

  static List<WorkspaceTabSpec> decodeList(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final Object? item in decoded)
          if (fromJson(item) case final WorkspaceTabSpec spec) spec,
      ];
    } on Object {
      return const [];
    }
  }

  static String encodeList(List<WorkspaceTabSpec> specs) =>
      jsonEncode([for (final WorkspaceTabSpec s in specs) s.toJson()]);
}
