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
import 'package:e1547/studio/widget/playlist.dart';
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

/// §650: the named-route stack lives in [AnyRouteObserver]
/// now (shared with the primary Navigator and the tabs).
class _SplitRouteObserver extends AnyRouteObserver {}

class SplitViewLayout extends StatefulWidget {
  const SplitViewLayout({
    super.key,
    required this.child,
    this.primaryNavigatorKey,
  });

  /// §653: primary panel bar expand/title Navigator.
  final GlobalKey<NavigatorState>? primaryNavigatorKey;

  /// Minimum width for two panels: desktop windows and
  /// large tablets in landscape. §1081: the shared
  /// tabs/windows breakpoint; width alone is not the
  /// gate (a wide phone in landscape stays out).
  static const double breakpoint = tabsWindowsBreakpoint;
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
        // §653: primary panel = primary session + system
        // media session; secondary gets its own below.
        final Widget primary = PanelPlaybackShell(
          playback: PlaylistPlayback.instance,
          navigatorKey: widget.primaryNavigatorKey,
          mediaSession: true,
          // §947: primary carries the inline menu rail;
          // its bar stays in the content area.
          hasInlineMenu: true,
          child: ScaffoldMessenger(
            child: DrawerModeScope(
              mode: primaryMode,
              onModeChanged: (mode) => settings.drawerMode.value = mode,
              child: widget.child,
            ),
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
            // §1081: split is part of the tabs/windows
            // system — tablet/PC only, never a phone
            // however wide its landscape is.
            if (!tabsWindowsEnabledForContext(context, width: width) ||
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
                PanelPlaybackShell(
                  navigatorKey: _secondaryKey,
                  child: ScaffoldMessenger(
                    child: DrawerModeScope(
                      mode: secondaryMode,
                      isSecondaryPanel: true,
                      identityId: settings.splitViewIdentity.value,
                      onIdentityChanged: (id) =>
                          settings.splitViewIdentity.value = id,
                      onModeChanged: (mode) =>
                          _setSecondaryMode(settings, mode),
                      child: PanelSourceScope(
                        // §650: stable key — switching source
                        // must not remount the panel Navigator
                        // and lose its current section.
                        key: const ValueKey('split-source'),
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
                                          horizontal
                                          ? 'vertical'
                                          : 'horizontal',
                                  onClose: () =>
                                      settings.splitViewEnabled.value = false,
                                  onSwap: () =>
                                      settings.splitViewSwapped.value =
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
                                      List<String>.of(
                                        _secondaryObserver.routes,
                                      ),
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

  /// §650: the identity [_client] was built for. Switching
  /// source keeps the previous bundle — and the child
  /// Navigator with its current section — mounted until
  /// the new source is ready, then swaps providers in
  /// place. The scope used to be keyed by identity, so a
  /// switch remounted the panel Navigator at its initial
  /// route instead of keeping the open section.
  int? _activeIdentityId;
  int _generation = 0;
  Object? _error;

  bool get _ownSource =>
      widget.identityId != 0 && widget.identityId != widget.primaryIdentityId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeActivate();
  }

  @override
  void didUpdateWidget(covariant PanelSourceScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identityId != widget.identityId ||
        oldWidget.primaryIdentityId != widget.primaryIdentityId) {
      _maybeActivate();
    }
  }

  void _maybeActivate() {
    if (!_ownSource) {
      if (_client != null) {
        // Back to the shared primary source: drop the own
        // bundle after this frame; the child Navigator
        // (GlobalKey) keeps its stack and section.
        final bundle = (_identities, _traits, _client, _cache);
        _identities = null;
        _traits = null;
        _client = null;
        _cache = null;
        _activeIdentityId = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          bundle.$3?.dispose();
          unawaited(bundle.$4?.dispose());
          bundle.$2?.dispose();
          bundle.$1?.dispose();
        });
      }
      return;
    }
    if (_activeIdentityId == widget.identityId) return;
    final int generation = ++_generation;
    final int identityId = widget.identityId;
    unawaited(() async {
      try {
        final AppStorage storage = context.read<AppStorage>();
        final ClientFactory factory = context.read<ClientFactory>();
        final bundle = await _activate(storage, factory, identityId);
        if (!mounted || generation != _generation) {
          bundle.$3.dispose();
          unawaited(bundle.$4.dispose());
          bundle.$2.dispose();
          bundle.$1.dispose();
          return;
        }
        final old = (_identities, _traits, _client, _cache);
        setState(() {
          _identities = bundle.$1;
          _traits = bundle.$2;
          _client = bundle.$3;
          _cache = bundle.$4;
          _activeIdentityId = identityId;
          _error = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          old.$3?.dispose();
          unawaited(old.$4?.dispose());
          old.$2?.dispose();
          old.$1?.dispose();
        });
      } on Object catch (error) {
        if (mounted && generation == _generation) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && generation == _generation) {
              setState(() => _error = error);
            }
          });
        }
      }
    }());
  }

  Future<(IdentityClient, TraitsClient, Client, BaseCacheManager)> _activate(
    AppStorage storage,
    ClientFactory factory,
    int identityId,
  ) async {
    final IdentityClient identities = IdentityClient(
      database: storage.sqlite,
      onCreate: factory.createDefaultIdentity,
    );
    await identities.activate(identityId);
    final TraitsClient traits = TraitsClient(
      database: storage.sqlite,
      onCreate: (id) async {
        final Identity? identity = await identities.getOrNull(id);
        if (identity == null) return null;
        return factory.createDefaultTraits(identity);
      },
    );
    await traits.activate(identities.identity.id);
    final int activeId = identities.identity.id;
    final Client client = factory.create(
      ClientConfig(
        identity: identities.identity,
        traits: traits.notifier,
        storage: storage,
        onHeadersChanged: (headers) {
          if (identities.identity.id != activeId) return;
          unawaited(
            identities.replaceSilently(
              identities.identity.copyWith(headers: headers),
            ),
          );
        },
      ),
    );
    return (
      identities,
      traits,
      client,
      createFileCache(dio: client.dio, database: storage.sqlite),
    );
  }

  @override
  void dispose() {
    _generation++;
    _client?.dispose();
    unawaited(_cache?.dispose());
    _traits?.dispose();
    _identities?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ownSource) return widget.child;
    if (_client == null) {
      if (_error != null) {
        return Scaffold(
          body: Center(
            child: Text(
              context.tr('Failed to open the second panel source: $_error'),
            ),
          ),
        );
      }
      // §1111 (Okami 2026-12-27 02:47 CST): «Con blep
      // ni siquiera se hace la busqueda, solo me lleva
      // a search». Searching from the new tab on a
      // source the tab was not on yet activates it
      // here first; the spinner unmounted the tab
      // Navigator for a frame, disposing its stack —
      // the pushed results page included — and the
      // remounted Navigator reopened at the tab's
      // saved route, '/search' with no query. Keep
      // the child mounted while the first own bundle
      // activates, served by the providers above like
      // a later switch keeps the previous bundle; the
      // providers swap in place when it is ready and
      // the open page rebuilds on the new source with
      // its params intact. The spinner overlays the
      // mounted child instead of replacing it.
      return Stack(
        children: [
          widget.child,
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x66000000),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        ],
      );
    }
    // While the next source activates, the previous
    // bundle keeps serving the mounted child.
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<IdentityClient>.value(value: _identities!),
        ChangeNotifierProvider<TraitsClient>.value(value: _traits!),
        Provider<Client>.value(value: _client!),
        Provider<BaseCacheManager>.value(value: _cache!),
      ],
      child: widget.child,
    );
  }
}
