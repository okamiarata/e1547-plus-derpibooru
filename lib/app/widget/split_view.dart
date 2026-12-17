import 'dart:async';

import 'package:e1547/app/data/drag_item.dart';
import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// §393: split view — two modes open at the same time in
/// independent panels, on desktop / large tablets only.
///
/// The primary panel is the existing app (its Navigator and
/// the one menu, §373) under a [DrawerModeScope] mirroring
/// [Settings.drawerMode]. The secondary panel is a second
/// [Navigator] over the same route table under its own
/// [DrawerModeScope], so its pages, drawer destinations and
/// mode switcher resolve against the secondary mode and its
/// navigation stack never touches the primary one. The
/// divider drags (ratio persisted in Settings) and the
/// secondary header switches its mode or closes the split.
///
/// Below [breakpoint] (phones, small tablets, narrow
/// windows) the setting stays saved but only the primary
/// panel shows, exactly as before.

/// §614: move the secondary split panel into a new
/// workspace tab. Provided by WorkspaceTabsLayout.
class MoveSplitToTabScope extends InheritedWidget {
  const MoveSplitToTabScope({
    super.key,
    required this.onMove,
    required super.child,
  });

  final void Function(DrawerMode mode, int identityId, List<String> routes)
  onMove;

  static MoveSplitToTabScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MoveSplitToTabScope>();

  @override
  bool updateShouldNotify(MoveSplitToTabScope oldWidget) =>
      onMove != oldWidget.onMove;
}

class _SplitRouteObserver extends AnyRouteObserver {
  final List<String> routes = [];

  void _sync(Route<dynamic>? route, {bool pop = false}) {
    final String? name = route?.settings.name;
    if (name == null) return;
    if (pop) {
      if (routes.isNotEmpty && routes.last == name) routes.removeLast();
    } else {
      routes.add(name);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync(route, pop: true);
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _sync(oldRoute, pop: true);
    _sync(newRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync(route, pop: true);
    super.didRemove(route, previousRoute);
  }
}

class SplitViewLayout extends StatefulWidget {
  const SplitViewLayout({super.key, required this.child});

  /// Minimum width for two panels: desktop windows and
  /// large tablets in landscape.
  static const double breakpoint = 1024;
  static const double dividerWidth = 14;
  static const double minRatio = 0.3;
  static const double maxRatio = 0.7;

  static bool isWide(double width) => width >= breakpoint;

  static double clampRatio(double ratio) => ratio.clamp(minRatio, maxRatio);

  final Widget child;

  @override
  State<SplitViewLayout> createState() => _SplitViewLayoutState();
}

class _SplitViewLayoutState extends State<SplitViewLayout> {
  final GlobalKey<NavigatorState> _secondaryKey = GlobalKey<NavigatorState>();
  final _SplitRouteObserver _secondaryObserver = _SplitRouteObserver();
  final HeroController _heroController =
      MaterialApp.createMaterialHeroController();

  void _setSecondaryMode(Settings settings, DrawerMode mode) {
    // §394: another mode shares the primary source again;
    // the same mode keeps its chosen secondary source.
    if (mode != settings.drawerMode.value) {
      settings.splitViewIdentity.value = 0;
    }
    if (settings.splitViewMode.value == mode &&
        settings.effectiveSplitViewMode == mode) {
      return;
    }
    settings.splitViewMode.value = mode;
    // The secondary panel restarts at the new mode's Home;
    // the primary stack is untouched.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _secondaryKey.currentState?.pushNamedAndRemoveUntil('/', (_) => false);
    });
  }

  Widget _panelMedia(
    BuildContext context,
    double width,
    double height,
    Widget child,
  ) {
    final MediaQueryData media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(size: Size(width, height)),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ListenableBuilder(
      listenable: Listenable.merge([
        settings.splitViewEnabled,
        settings.splitViewMode,
        settings.splitViewRatio,
        settings.splitViewOrientation,
        settings.splitViewSwapped,
        settings.splitViewIdentity,
        settings.identity,
        settings.drawerMode,
        settings.disabledDrawerModes,
        settings.drawerModeOrder,
      ]),
      builder: (context, _) {
        final DrawerMode primaryMode = settings.drawerMode.value;
        // §612: each panel/tab/window owns its
        // ScaffoldMessenger, so action SnackBars
        // (Bookmarked locally, like, follow, export,
        // errors) show only where the action happened,
        // never duplicated in the other panel.
        final Widget primary = ScaffoldMessenger(
          child: DrawerModeScope(
            mode: primaryMode,
            onModeChanged: (mode) => settings.drawerMode.value = mode,
            child: widget.child,
          ),
        );
        // §394: one enabled mode is enough when the second
        // panel shows that same mode on another source.
        final bool canSplit =
            settings.splitViewEnabled.value &&
            settings.enabledDrawerModes.isNotEmpty;
        if (!canSplit) return primary;
        return LayoutBuilder(
          builder: (context, constraints) {
            final double width = constraints.maxWidth;
            final double height = constraints.maxHeight;
            if (!SplitViewLayout.isWide(width) ||
                !width.isFinite ||
                !height.isFinite) {
              return primary;
            }
            final DrawerMode secondaryMode = settings.effectiveSplitViewMode;
            final double ratio = SplitViewLayout.clampRatio(
              settings.splitViewRatio.value,
            );
            // §393 orientation choice: vertical = panels
            // side by side, horizontal = stacked.
            final bool horizontal = settings.splitViewHorizontal;
            final double available =
                (horizontal ? height : width) - SplitViewLayout.dividerWidth;
            final double primaryExtent = available * ratio;
            final double secondaryExtent = available - primaryExtent;
            final double primaryWidth = horizontal ? width : primaryExtent;
            final double primaryHeight = horizontal ? primaryExtent : height;
            final double secondaryWidth = horizontal ? width : secondaryExtent;
            final double secondaryHeight = horizontal
                ? secondaryExtent
                : height;
            final RouterDrawerController controller = context
                .watch<RouterDrawerController>();
            final ThemeData theme = Theme.of(context);
            final bool rtl = Directionality.of(context) == TextDirection.rtl;
            final Widget primaryPanel = SizedBox(
              key: const ValueKey('split-primary-panel'),
              width: primaryWidth,
              height: primaryHeight,
              child: _panelMedia(context, primaryWidth, primaryHeight, primary),
            );
            // §393: draggable divider. Dragging resizes
            // both panels; the ratio persists.
            final Widget divider = MouseRegion(
              cursor: horizontal
                  ? SystemMouseCursors.resizeRow
                  : SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                key: const ValueKey('split-view-divider'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: horizontal
                    ? null
                    : (details) {
                        final double delta =
                            ((rtl ? -details.delta.dx : details.delta.dx) /
                                available) *
                            (settings.splitViewSwapped.value ? -1 : 1);
                        settings.splitViewRatio.value =
                            SplitViewLayout.clampRatio(ratio + delta);
                      },
                onVerticalDragUpdate: horizontal
                    ? (details) {
                        settings
                            .splitViewRatio
                            .value = SplitViewLayout.clampRatio(
                          ratio +
                              details.delta.dy /
                                  available *
                                  (settings.splitViewSwapped.value ? -1 : 1),
                        );
                      }
                    : null,
                onDoubleTap: () => settings.splitViewRatio.value = 0.5,
                child: Container(
                  width: horizontal ? width : SplitViewLayout.dividerWidth,
                  height: horizontal ? SplitViewLayout.dividerWidth : height,
                  color: theme.dividerColor.withValues(alpha: 0.35),
                  child: Icon(
                    horizontal ? Icons.drag_handle : Icons.drag_indicator,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
            final Widget secondaryPanel = SizedBox(
              key: const ValueKey('split-secondary-panel'),
              width: secondaryWidth,
              height: secondaryHeight,
              child: _panelMedia(
                context,
                secondaryWidth,
                secondaryHeight,
                ScaffoldMessenger(
                  child: DrawerModeScope(
                    mode: secondaryMode,
                    isSecondaryPanel: true,
                    identityId: settings.splitViewIdentity.value,
                    onIdentityChanged: (id) =>
                        settings.splitViewIdentity.value = id,
                    onModeChanged: (mode) => _setSecondaryMode(settings, mode),
                    child: PanelSourceScope(
                      key: ValueKey(
                        'split-source-${settings.splitViewIdentity.value}',
                      ),
                      identityId: settings.splitViewIdentity.value,
                      primaryIdentityId: settings.identity.value,
                      child: DragTarget<FluffyDragItem>(
                        // §606: drop a post on the second
                        // panel to open it there, with the
                        // panel's own source/account.
                        onAcceptWithDetails: (details) {
                          final BuildContext? ctx =
                              _secondaryKey.currentContext;
                          if (ctx != null && ctx.mounted) {
                            defaultPushPostDetail(ctx, details.data.post);
                          }
                        },
                        builder: (context, candidate, rejected) => Container(
                          decoration: candidate.isNotEmpty
                              ? BoxDecoration(
                                  border: Border.all(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    width: 2,
                                  ),
                                )
                              : null,
                          child: Column(
                            children: [
                              _SplitPanelHeader(
                                mode: secondaryMode,
                                // §394: every enabled mode, the
                                // primary one included (same mode,
                                // another source via the picker
                                // beside Collapse menu).
                                modes: settings.enabledDrawerModes,
                                onModeChanged: (mode) =>
                                    _setSecondaryMode(settings, mode),
                                horizontal: horizontal,
                                onToggleOrientation: () =>
                                    settings.splitViewOrientation.value =
                                        horizontal ? 'vertical' : 'horizontal',
                                onClose: () =>
                                    settings.splitViewEnabled.value = false,
                                onSwap: () => settings.splitViewSwapped.value =
                                    !settings.splitViewSwapped.value,
                                onMoveToTab: () {
                                  final MoveSplitToTabScope? scope =
                                      MoveSplitToTabScope.maybeOf(context);
                                  if (scope == null) return;
                                  scope.onMove(
                                    secondaryMode,
                                    settings.splitViewIdentity.value == 0
                                        ? settings.identity.value
                                        : settings.splitViewIdentity.value,
                                    List<String>.of(_secondaryObserver.routes),
                                  );
                                  // Close origin split, no duplicate.
                                  settings.splitViewEnabled.value = false;
                                  settings.splitViewSwapped.value = false;
                                },
                              ),
                              Expanded(
                                child: Provider<AnyRouteObserver>.value(
                                  value: _secondaryObserver,
                                  child: HeroControllerScope(
                                    controller: _heroController,
                                    child: Navigator(
                                      key: _secondaryKey,
                                      initialRoute: '/',
                                      observers: [
                                        _secondaryObserver,
                                        RouteLoggerObserver(),
                                        // §441: menus above the player.
                                        ModalMenuObserver(),
                                      ],
                                      onGenerateRoute: (routeSettings) {
                                        final WidgetBuilder? builder =
                                            controller.routes[routeSettings
                                                .name];
                                        if (builder == null) return null;
                                        return MaterialPageRoute<dynamic>(
                                          settings: routeSettings,
                                          builder: builder,
                                        );
                                      },
                                      onUnknownRoute: (routeSettings) =>
                                          MaterialPageRoute<dynamic>(
                                            settings: routeSettings,
                                            builder: (_) => Scaffold(
                                              appBar: AppBar(
                                                title: Text(
                                                  context.tr('Split view'),
                                                ),
                                              ),
                                              body: Center(
                                                child: Text(
                                                  context.tr(
                                                    'Unknown route: ${routeSettings.name}',
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            final bool swapped = settings.splitViewSwapped.value;
            return Flex(
              direction: horizontal ? Axis.vertical : Axis.horizontal,
              children: swapped
                  ? [secondaryPanel, divider, primaryPanel]
                  : [primaryPanel, divider, secondaryPanel],
            );
          },
        );
      },
    );
  }
}

/// §393: secondary panel chrome — its mode (switchable),
/// and the close-split button. The panel's pages keep
/// their own app bars below it.
class _SplitPanelHeader extends StatelessWidget {
  const _SplitPanelHeader({
    required this.mode,
    required this.modes,
    required this.onModeChanged,
    required this.horizontal,
    required this.onToggleOrientation,
    required this.onClose,
    required this.onSwap,
    required this.onMoveToTab,
  });

  final DrawerMode mode;
  final List<DrawerMode> modes;
  final ValueChanged<DrawerMode> onModeChanged;
  final bool horizontal;
  final VoidCallback onToggleOrientation;
  final VoidCallback onClose;
  final VoidCallback onSwap;
  final VoidCallback onMoveToTab;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            // §425: icon, label and chevron are one whole
            // dropdown zone; tapping any of them opens it.
            PopupMenuButton<DrawerMode>(
              tooltip: context.tr('Second panel mode'),
              padding: EdgeInsets.zero,
              onSelected: onModeChanged,
              itemBuilder: (context) => [
                for (final DrawerMode value in modes)
                  PopupMenuItem<DrawerMode>(
                    value: value,
                    child: Row(
                      children: [
                        Icon(value == mode ? value.icon : value.outlinedIcon),
                        const SizedBox(width: 12),
                        Text(value.label),
                      ],
                    ),
                  ),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        mode.icon,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        context.tr(mode.label),
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: horizontal
                  ? 'Vertical split (side by side)'
                  : 'Horizontal split (stacked)',
              icon: Icon(
                horizontal
                    ? Icons.view_column_outlined
                    : Icons.view_stream_outlined,
              ),
              onPressed: onToggleOrientation,
            ),
            IconButton(
              key: const ValueKey('split-swap-button'),
              tooltip: context.tr('Swap split panels'),
              icon: Icon(horizontal ? Icons.swap_vert : Icons.swap_horiz),
              onPressed: onSwap,
            ),
            IconButton(
              key: const ValueKey('split-move-to-tab-button'),
              tooltip: context.tr('Move split to new tab'),
              icon: const Icon(Icons.tab),
              onPressed: onMoveToTab,
            ),
            IconButton(
              tooltip: context.tr('Close split view'),
              icon: const Icon(Icons.close),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

/// §394: the secondary panel's own source. When the user
/// picked another source for the second panel (same mode,
/// another source), this overrides the identity, traits,
/// client and file-cache providers for the secondary
/// subtree only, built exactly like the primary providers
/// (see `lib/app/widget/provider.dart`) but activated on
/// [identityId] and never writing back to
/// `Settings.identity`. Switching source inside one panel
/// therefore never moves the other panel. With no source
/// chosen (0) or the primary source itself, the primary
/// providers are shared as before (§393).
class PanelSourceScope extends StatefulWidget {
  const PanelSourceScope({
    super.key,
    required this.identityId,
    required this.primaryIdentityId,
    required this.child,
  });

  final int identityId;
  final int primaryIdentityId;
  final Widget child;

  @override
  State<PanelSourceScope> createState() => _PanelSourceScopeState();
}

class _PanelSourceScopeState extends State<PanelSourceScope> {
  IdentityClient? _identities;
  TraitsClient? _traits;
  Client? _client;
  BaseCacheManager? _cache;
  Future<void>? _ready;

  bool get _ownSource =>
      widget.identityId != 0 && widget.identityId != widget.primaryIdentityId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ownSource && _ready == null) {
      _ready = _activate();
    }
  }

  Future<void> _activate() async {
    final AppStorage storage = context.read<AppStorage>();
    final ClientFactory factory = context.read<ClientFactory>();
    final IdentityClient identities = IdentityClient(
      database: storage.sqlite,
      onCreate: factory.createDefaultIdentity,
    );
    await identities.activate(widget.identityId);
    final TraitsClient traits = TraitsClient(
      database: storage.sqlite,
      onCreate: (id) async {
        final Identity? identity = await identities.getOrNull(id);
        if (identity == null) return null;
        return factory.createDefaultTraits(identity);
      },
    );
    await traits.activate(identities.identity.id);
    final int identityId = identities.identity.id;
    final Client client = factory.create(
      ClientConfig(
        identity: identities.identity,
        traits: traits.notifier,
        storage: storage,
        onHeadersChanged: (headers) {
          if (identities.identity.id != identityId) return;
          unawaited(
            identities.replaceSilently(
              identities.identity.copyWith(headers: headers),
            ),
          );
        },
      ),
    );
    _identities = identities;
    _traits = traits;
    _client = client;
    _cache = createFileCache(dio: client.dio, database: storage.sqlite);
  }

  @override
  void dispose() {
    _client?.dispose();
    unawaited(_cache?.dispose());
    _traits?.dispose();
    _identities?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ownSource) return widget.child;
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Text(
                context.tr(
                  'Failed to open the second panel source: ${snapshot.error}',
                ),
              ),
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done ||
            _client == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return MultiProvider(
          providers: [
            ChangeNotifierProvider<IdentityClient>.value(value: _identities!),
            ChangeNotifierProvider<TraitsClient>.value(value: _traits!),
            Provider<Client>.value(value: _client!),
            Provider<BaseCacheManager>.value(value: _cache!),
          ],
          child: widget.child,
        );
      },
    );
  }
}
