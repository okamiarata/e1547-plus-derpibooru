import 'dart:io';

import 'package:e1547/app/data/drag_item.dart';
import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/new_tab.dart';
import 'package:e1547/app/widget/split_view.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/playlist.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// §609: workspace tabs on desktop / large tablets.
///
/// The first tab is the primary app (its menu, Navigator
/// and split view, untouched). Every extra tab is its own
/// Navigator under its own [DrawerModeScope] +
/// [PanelSourceScope]: mode, section, source/account,
/// navigation and search are independent of the primary
/// tab, of other tabs and of the split panel, and a
/// source switch inside a tab only moves that tab
/// (like/bookmark use its exact account). Tabs can be
/// created, closed, duplicated, reordered by dragging,
/// moved to the split panel, or detached into an
/// independent FluffyHoofs window (a new process of this
/// same executable — §608 identity — carrying the tab's
/// mode/source/section; the live stack/scroll do not
/// transfer, that is the honest Flutter limit).
///
/// Below [SplitViewLayout.breakpoint] no tab bar shows
/// and the primary app renders exactly as before.
/// §1081: tablet/PC only — a phone never gets the tab
/// bar (or the §1080 new tab page behind its +),
/// however wide its landscape is; saved tab specs are
/// kept untouched and come back on tablet/PC.
/// §832: a tab drag ending well below the bar and not
/// accepted by a target (reorder/split) detaches into a
/// new window; an accepted drop never also detaches.
bool workspaceTabDragDetaches({
  required double endDy,
  required bool wasAccepted,
}) => !wasAccepted && endDy > 160;

class WorkspaceTabsLayout extends StatefulWidget {
  const WorkspaceTabsLayout({super.key, required this.child});

  final Widget child;

  @override
  State<WorkspaceTabsLayout> createState() => _WorkspaceTabsLayoutState();
}

class _WorkspaceTabsLayoutState extends State<WorkspaceTabsLayout> {
  final Map<int, GlobalKey<NavigatorState>> _keys = {};
  final Map<int, AnyRouteObserver> _observers = {};
  // §899 (Okami 2026-12-21 21:22 CST: «El menu no esta
  // marcando en que seccion estoy», Picarto Recommended
  // in an extra desktop tab): extra tabs carry the one
  // inline menu (§740) but their Navigator had no
  // DrawerSelectionObserver — only the primary
  // Navigator did (§397) — so the rail kept the primary
  // tab's selection and marked nothing in the extra
  // tab's sections. Each extra tab now observes its own
  // destination routes; the shared selection follows
  // the active tab, and the primary's selection is
  // restored when its tab comes back. Split secondary
  // keeps §393 (no inline menu, never steals).
  final Map<int, DrawerSelectionObserver> _selectionObservers = {};
  final Map<int, String> _tabRoutes = {};
  int _lastActiveTab = 0;
  String? _primarySelection;
  final Map<int, HeroController> _heroes = {};
  int _nextId = 1;
  final List<int> _ids = [];

  GlobalKey<NavigatorState> _keyFor(int id) =>
      _keys.putIfAbsent(id, GlobalKey<NavigatorState>.new);
  AnyRouteObserver _observerFor(int id) =>
      _observers.putIfAbsent(id, AnyRouteObserver.new);
  DrawerSelectionObserver _selectionObserverFor(int id) =>
      _selectionObservers.putIfAbsent(
        id,
        () => DrawerSelectionObserver(
          onDestinationRoute: (route) => _tabRoutes[id] = route,
        ),
      );
  HeroController _heroFor(int id) =>
      _heroes.putIfAbsent(id, MaterialApp.createMaterialHeroController);

  void _syncIds(int count) {
    while (_ids.length < count) {
      _ids.add(_nextId++);
    }
    while (_ids.length > count) {
      final int id = _ids.removeLast();
      _keys.remove(id);
      _observers.remove(id);
      _selectionObservers.remove(id);
      _tabRoutes.remove(id);
      _heroes.remove(id);
    }
  }

  void _save(Settings settings, List<WorkspaceTabSpec> specs) {
    settings.workspaceTabSpecs = specs;
    if (settings.activeWorkspaceTab.value > specs.length) {
      settings.activeWorkspaceTab.value = specs.length;
    }
  }

  void _newTab(Settings settings, {WorkspaceTabSpec? spec, Post? post}) {
    final List<WorkspaceTabSpec> specs = [...settings.workspaceTabSpecs];
    specs.add(
      spec ??
          // §1080: + opens the browser-style new tab
          // page (mode/general shortcut grids + search
          // with that mode's source button), not a
          // duplicate of the current section. Duplicate
          // tab and post drops still copy their spec.
          WorkspaceTabSpec(
            mode: settings.drawerMode.value,
            identityId: settings.identity.value,
            route: newTabRoute,
          ),
    );
    _save(settings, specs);
    settings.activeWorkspaceTab.value = specs.length;
    if (post != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final BuildContext? ctx = _keyFor(_ids.last).currentContext;
        if (ctx != null && ctx.mounted) defaultPushPostDetail(ctx, post);
      });
    }
  }

  void _closeTab(Settings settings, int index) {
    final List<WorkspaceTabSpec> specs = [...settings.workspaceTabSpecs];
    if (index < 0 || index >= specs.length) return;
    specs.removeAt(index);
    if (index < _ids.length) {
      final int id = _ids.removeAt(index);
      _keys.remove(id);
      _observers.remove(id);
      _selectionObservers.remove(id);
      _tabRoutes.remove(id);
      _heroes.remove(id);
    }
    _save(settings, specs);
    if (settings.activeWorkspaceTab.value > index) {
      settings.activeWorkspaceTab.value--;
    }
  }

  void _reorder(Settings settings, int from, int to) {
    final List<WorkspaceTabSpec> specs = [...settings.workspaceTabSpecs];
    if (from == to || from < 0 || to < 0 || from >= specs.length) return;
    final WorkspaceTabSpec spec = specs.removeAt(from);
    specs.insert(to.clamp(0, specs.length), spec);
    final int id = _ids.removeAt(from);
    _ids.insert(to.clamp(0, _ids.length), id);
    _save(settings, specs);
    settings.activeWorkspaceTab.value = to + 1;
  }

  void _moveToSplit(Settings settings, WorkspaceTabSpec spec) {
    settings.splitViewMode.value = spec.mode;
    settings.splitViewIdentity.value = spec.identityId;
    settings.splitViewEnabled.value = true;
    settings.activeWorkspaceTab.value = 0;
  }

  Future<void> _detach(
    BuildContext context,
    Settings settings,
    int index,
    WorkspaceTabSpec spec,
  ) async {
    if (kIsWeb ||
        !(Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Independent windows are desktop-only.')),
      );
      return;
    }
    try {
      await Process.start(Platform.resolvedExecutable, [
        '--fluffyhoofs-tab',
        spec.mode.name,
        '${spec.identityId}',
        spec.route,
      ], mode: ProcessStartMode.detached);
      if (index >= 0) _closeTab(settings, index);
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open a new window: $e')),
        );
      }
    }
  }

  Widget _tabContent(
    BuildContext context,
    Settings settings,
    int index,
    WorkspaceTabSpec spec,
  ) {
    final RouterDrawerController controller = context
        .watch<RouterDrawerController>();
    final int id = _ids[index];
    // §653: each tab its own playback session/bar/queue/
    // origin like; keyed by tab id so reordering keeps it.
    return PanelPlaybackShell(
      key: ValueKey('tab-playback-$id'),
      navigatorKey: _keyFor(id),
      // §947: tabs carry the inline menu (§740); their
      // bar stays in the content area, off the rail.
      hasInlineMenu: true,
      child: ScaffoldMessenger(
        child: DrawerModeScope(
          mode: spec.mode,
          isSecondaryPanel: true,
          // §740: full-screen tab = inline menu like primary.
          hasInlineMenu: true,
          identityId: spec.identityId,
          onIdentityChanged: (identityId) {
            final List<WorkspaceTabSpec> specs = [
              ...settings.workspaceTabSpecs,
            ];
            if (index < specs.length) {
              specs[index] = specs[index].copyWith(identityId: identityId);
              _save(settings, specs);
            }
          },
          onModeChanged: (mode) {
            final List<WorkspaceTabSpec> specs = [
              ...settings.workspaceTabSpecs,
            ];
            if (index < specs.length) {
              specs[index] = specs[index].copyWith(mode: mode, route: '/');
              _save(settings, specs);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _keyFor(
                  id,
                ).currentState?.pushNamedAndRemoveUntil('/', (_) => false);
              });
            }
          },
          child: PanelSourceScope(
            // §650: stable per tab — switching source keeps
            // the tab Navigator and its current section.
            key: ValueKey('tab-source-$id'),
            identityId: spec.identityId,
            primaryIdentityId: settings.identity.value,
            child: Provider<AnyRouteObserver>.value(
              value: _observerFor(id),
              child: HeroControllerScope(
                controller: _heroFor(id),
                // §740: the tab carries the one menu (rail
                // when collapsed, drawer when expanded),
                // exactly like the primary tab; without this
                // desktop extra tabs showed only a hamburger.
                child: RouterDrawerMenuLayout(
                  navigatorKey: _keyFor(id),
                  child: Navigator(
                    key: _keyFor(id),
                    initialRoute: spec.route,
                    // §684: a tab opening on its saved section
                    // keeps Home beneath it, so back returns
                    // instead of trapping on a single route.
                    onGenerateInitialRoutes: (_, route) => route == newTabRoute
                        ? [
                            MaterialPageRoute<dynamic>(
                              settings: const RouteSettings(name: newTabRoute),
                              builder: (_) => _newTabPage(settings, index),
                            ),
                          ]
                        : initialRoutesWithHome(
                            route,
                            controller.routes,
                            unknownBuilder: (_) => Scaffold(
                              appBar: AppBar(title: Text(spec.mode.label)),
                              body: const Center(
                                child: Text('Unknown section'),
                              ),
                            ),
                          ),
                    observers: [
                      _observerFor(id),
                      // §899: the tab's own menu marks the
                      // tab's own section.
                      _selectionObserverFor(id),
                      RouteLoggerObserver(),
                      ModalMenuObserver(),
                    ],
                    onGenerateRoute: (routeSettings) {
                      if (routeSettings.name == newTabRoute) {
                        return MaterialPageRoute<dynamic>(
                          settings: routeSettings,
                          builder: (_) => _newTabPage(settings, index),
                        );
                      }
                      final WidgetBuilder? builder =
                          controller.routes[routeSettings.name];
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
                            appBar: AppBar(title: Text(spec.mode.label)),
                            body: const Center(child: Text('Unknown section')),
                          ),
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// §1080: the new tab page records where this tab
  /// went (mode + route) without resetting its
  /// Navigator, so the chip relabels and a restart
  /// restores the section it opened.
  Widget _newTabPage(Settings settings, int index) {
    return NewTabPage(
      onTabChanged: (mode, route) {
        final List<WorkspaceTabSpec> specs = [...settings.workspaceTabSpecs];
        if (index < specs.length) {
          specs[index] = specs[index].copyWith(mode: mode, route: route);
          _save(settings, specs);
        }
      },
    );
  }

  /// §851 (Okami 2026-12-21 13:03 CST): right-click
  /// options on EVERY tab. The primary tab had
  /// `onSecondaryTapDown: null` (spec == null), so
  /// right-clicking it — the tab Okami was on — gave
  /// no menu at all, above all no «open in a separate
  /// window». Primary offers duplicate + independent
  /// window (a copy; the primary itself never closes);
  /// extra tabs keep split/close too.
  Future<void> _showTabMenu(
    BuildContext context,
    Settings settings, {
    required int tabIndex,
    required Offset globalPosition,
    WorkspaceTabSpec? spec,
  }) async {
    final WorkspaceTabSpec effectiveSpec =
        spec ??
        WorkspaceTabSpec(
          mode: settings.drawerMode.value,
          identityId: settings.identity.value,
        );
    final String? choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        globalPosition.dx,
        globalPosition.dy,
      ),
      items: [
        const PopupMenuItem(value: 'duplicate', child: Text('Duplicate tab')),
        if (spec != null)
          const PopupMenuItem(
            value: 'split',
            child: Text('Move to split view'),
          ),
        const PopupMenuItem(
          value: 'detach',
          child: Text('Open in independent window'),
        ),
        if (spec != null)
          const PopupMenuItem(value: 'close', child: Text('Close tab')),
      ],
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'duplicate':
        _newTab(settings, spec: effectiveSpec);
      case 'split':
        _moveToSplit(settings, effectiveSpec);
      case 'detach':
        await _detach(
          context,
          settings,
          spec == null ? -1 : tabIndex - 1,
          effectiveSpec,
        );
      case 'close':
        _closeTab(settings, tabIndex - 1);
    }
  }

  Widget _tabChip(
    BuildContext context,
    Settings settings, {
    required int tabIndex,
    required String label,
    required IconData icon,
    WorkspaceTabSpec? spec,
  }) {
    final bool active = settings.activeWorkspaceTab.value == tabIndex;
    final ThemeData theme = Theme.of(context);
    // §949: pointer-up activation beside the tap — the
    // plain-drag Draggable below wins the arena on a
    // micro-moving mouse click and the tap never fires.
    final ClickActivationGuard guard = ClickActivationGuard();
    void activate() {
      if (guard.tryRun()) {
        settings.activeWorkspaceTab.value = tabIndex;
      }
    }

    final Widget chip = Material(
      color: active
          ? theme.colorScheme.surfaceContainerHighest
          : Colors.transparent,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
      child: InkWell(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
        onTap: activate,
        onSecondaryTapDown: (details) => _showTabMenu(
          context,
          settings,
          tabIndex: tabIndex,
          globalPosition: details.globalPosition,
          spec: spec,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PointerClickActivator(
                onActivate: activate,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // §844 (Okami 2026-12-21 12:08 CST): a dot
                    // marks the active tab — the background
                    // tint alone was too subtle, above all
                    // with duplicate labels side by side. The
                    // slot is reserved on every tab (invisible
                    // when inactive) so the bar does not shift
                    // when the active tab changes.
                    SizedBox(
                      width: 8,
                      child: Center(
                        child: Container(
                          key: active
                              ? ValueKey('workspace-tab-active-dot-$tabIndex')
                              : null,
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: active
                                ? theme.colorScheme.primary
                                : Colors.transparent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(icon, size: 16, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Text(label, style: theme.textTheme.labelLarge),
                    // §844 (Okami 2026-12-21 12:09 CST): the tab
                    // carrying the active split view wears the
                    // split icon (the app's canonical
                    // view_column, filled as in the menu). Split
                    // lives in the primary tab only, so only
                    // that chip can wear it; extra tabs never do.
                    if (tabIndex == 0 && settings.splitViewEnabled.value) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: context.tr('Split view'),
                        child: Icon(
                          Icons.view_column,
                          key: const ValueKey('workspace-tab-split-icon'),
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (spec != null) ...[
                const SizedBox(width: 4),
                // §739: usable tap target, not just the glyph.
                // §949: pointer-up too, like the chip label.
                PointerClickActivator(
                  onActivate: () => _closeTab(settings, tabIndex - 1),
                  child: InkWell(
                    onTap: () {},
                    child: const SizedBox(
                      width: 24,
                      height: 24,
                      child: Icon(Icons.close, size: 16),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    // §832 (Okami 2026-12-20 16:22 CST): tabs drag
    // with a plain mouse/touch drag, not only long
    // press (desktop never discovered it, and the
    // primary tab was not draggable at all). Drag
    // onto another tab to reorder, into the content
    // to activate split view, or well below the bar
    // to detach into a new window. Dropping a post
    // on a tab opens it in that tab.
    final WorkspaceTabSpec effectiveSpec =
        spec ??
        WorkspaceTabSpec(
          mode: settings.drawerMode.value,
          identityId: settings.identity.value,
        );
    return DragTarget<FluffyDragItem>(
      onAcceptWithDetails: (details) {
        settings.activeWorkspaceTab.value = tabIndex;
        if (spec == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final BuildContext? ctx = _keyFor(_ids[tabIndex - 1]).currentContext;
          if (ctx != null && ctx.mounted) {
            defaultPushPostDetail(ctx, details.data.post);
          }
        });
      },
      builder: (context, candidate, rejected) => Container(
        decoration: candidate.isNotEmpty
            ? BoxDecoration(
                border: Border.all(color: theme.colorScheme.primary, width: 2),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(10),
                ),
              )
            : null,
        child: DragTarget<int>(
          onWillAcceptWithDetails: (details) => details.data != tabIndex,
          onAcceptWithDetails: (details) {
            // Extra tabs reorder among themselves;
            // dropping on the primary tab moves the
            // extra to the first extra position.
            if (details.data > 0) {
              _reorder(
                settings,
                details.data - 1,
                tabIndex == 0 ? 0 : tabIndex - 1,
              );
            }
          },
          builder: (context, candidate, rejected) => Container(
            decoration: candidate.isNotEmpty
                ? BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: theme.colorScheme.primary,
                        width: 3,
                      ),
                    ),
                  )
                : null,
            child: LongPressDraggable<int>(
              // §1131: a click must never start the drag
              // session (see clickDragDelay) — reorder,
              // split and detach still work holding a beat.
              delay: clickDragDelay,
              data: tabIndex,
              feedback: Material(elevation: 6, child: chip),
              childWhenDragging: Opacity(opacity: 0.35, child: chip),
              onDragEnd: (details) {
                if (workspaceTabDragDetaches(
                  endDy: details.offset.dy,
                  wasAccepted: details.wasAccepted,
                )) {
                  _detach(
                    context,
                    settings,
                    spec == null ? -1 : tabIndex - 1,
                    effectiveSpec,
                  );
                }
              },
              child: chip,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // §739: this layout sits in MaterialApp.builder, above
    // the Navigator, so the tab bar has no Overlay ancestor.
    // The "+" tooltip and the chips' LongPressDraggable both
    // require one and threw "No Overlay widget found",
    // painting the §404 error surface (huge yellow "!") in
    // place of the button. Give the whole layout its own
    // Overlay; the entry builder keeps rebuilding from the
    // listenables inside, and tooltip/drag feedback float
    // above the bar. The content Navigator keeps its own
    // Overlay for routes/menus, untouched.
    // §949 (Okami 2026-12-24 04:19 CST, log): right-click
    // on a tab threw «Null check operator used on a null
    // value» in Navigator.of inside showMenu — this layout
    // sits in MaterialApp.builder ABOVE the app Navigator,
    // so the tab bar had no Navigator ancestor at all and
    // the §851 tab menu never opened. The layout gets its
    // own Navigator: the tab menu (and any dialog from the
    // bar) pushes here, above the bar and the content,
    // with global positions intact; content Navigators
    // keep their own routes untouched.
    return Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (context) => Navigator(
            onGenerateRoute: (routeSettings) => MaterialPageRoute<dynamic>(
              settings: routeSettings,
              builder: _buildLayout,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLayout(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ListenableBuilder(
      listenable: Listenable.merge([
        settings.workspaceTabs,
        settings.activeWorkspaceTab,
        settings.drawerMode,
        settings.identity,
        // §844: split icon on the primary tab chip.
        settings.splitViewEnabled,
      ]),
      builder: (context, _) {
        // §949: one click on + creates one tab, even when
        // the horizontal scroll view wins the arena.
        final ClickActivationGuard newTabGuard = ClickActivationGuard();
        void newTab() {
          if (newTabGuard.tryRun()) _newTab(settings);
        }

        final List<WorkspaceTabSpec> specs = settings.workspaceTabSpecs;
        _syncIds(specs.length);
        return LayoutBuilder(
          builder: (context, constraints) {
            if (!tabsWindowsEnabledForContext(
              context,
              width: constraints.maxWidth,
            )) {
              return widget.child;
            }
            final int active = settings.activeWorkspaceTab.value.clamp(
              0,
              specs.length,
            );
            // §899: the shared menu selection belongs to
            // the visible tab. Leaving the primary tab
            // remembers its selection; entering a tab
            // applies that tab's last destination route
            // (its spec route until it navigates).
            if (active != _lastActiveTab) {
              // §910 (Okami 2026-12-22: «Aun se
              // desaparece el menu colapsado al usar
              // pantalla completa»): the fullscreen
              // menu hold is global, but tabs stay
              // alive in the IndexedStack — a
              // fullscreen page left hidden in the
              // tab being left hid the collapsed menu
              // (and the bar) in the tab being
              // entered, with nothing there to bring
              // it back. The hold belongs to the
              // visible tab: switching tabs clears
              // it, and returning to that fullscreen
              // keeps the menu until its frame
              // toggles again — the menu wins.
              resetFullscreenMenuHidden();
              final RouterDrawerController controller = context
                  .read<RouterDrawerController>();
              if (_lastActiveTab == 0) {
                _primarySelection = controller.drawerSelection;
              }
              _lastActiveTab = active;
              final String? target = active == 0
                  ? _primarySelection
                  : (_tabRoutes[_ids[active - 1]] ?? specs[active - 1].route);
              if (target != null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) controller.setDrawerSelectionPath(target);
                });
              }
            }
            // §675: edge-to-edge puts this tab bar at y=0,
            // so on a tablet it painted under the status /
            // notification bar (tab label over the clock).
            // The bar background still fills the status
            // area, but the chips sit below viewPadding.top;
            // the content below then sees the top inset as
            // consumed, so its AppBars, menu and split
            // panels do not add it a second time. Desktop
            // viewPadding.top is 0, narrow layouts return
            // the child untouched above, and the fullscreen
            // player (immersive, inset already 0) is intact.
            final MediaQueryData media = MediaQuery.of(context);
            final double topInset = media.viewPadding.top;
            return Column(
              children: [
                // §1131: touching the tab bar first prunes
                // modal-menu routes stranded on a disposed
                // Navigator (§1077), so a dead overlay count
                // can never keep chrome above the content
                // swallowing the bar's clicks; a genuinely
                // open menu is active and untouched. The
                // bar itself stays a Column sibling above
                // the content — no expanded player, menu or
                // barrier inside a tab can cover it.
                Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) => ModalMenuObserver.pruneStale(),
                  child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    child: Padding(
                      padding: EdgeInsets.only(top: topInset),
                      child: SizedBox(
                        height: 40,
                        child: Row(
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    _tabChip(
                                      context,
                                      settings,
                                      tabIndex: 0,
                                      label: settings.drawerMode.value.label,
                                      icon: settings.drawerMode.value.icon,
                                    ),
                                    for (int i = 0; i < specs.length; i++)
                                      _tabChip(
                                        context,
                                        settings,
                                        tabIndex: i + 1,
                                        // §1080: a fresh tab says
                                        // «New tab» until it
                                        // navigates to a mode,
                                        // section or search.
                                        label: specs[i].isNewTab
                                            ? context.tr('New tab')
                                            : specs[i].mode.label,
                                        icon: specs[i].isNewTab
                                            ? Icons.tab_outlined
                                            : specs[i].mode.icon,
                                        spec: specs[i],
                                      ),
                                    // §739: fixed normal size and tap
                                    // target whatever the tab count.
                                    PointerClickActivator(
                                      onActivate: newTab,
                                      child: IconButton(
                                        tooltip: 'New tab',
                                        iconSize: 24,
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 40,
                                          minHeight: 40,
                                        ),
                                        icon: const Icon(Icons.add),
                                        onPressed: newTab,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // §606: drop a post here to open it in
                            // a new tab with its panel's source.
                            DragTarget<FluffyDragItem>(
                              onAcceptWithDetails: (details) => _newTab(
                                settings,
                                spec: WorkspaceTabSpec(
                                  mode: details.data.mode,
                                  identityId: details.data.identityId,
                                ),
                                post: details.data.post,
                              ),
                              builder: (context, candidate, rejected) =>
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Icon(
                                      Icons.open_in_new,
                                      color: candidate.isNotEmpty
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.primary
                                          : Theme.of(context).disabledColor,
                                    ),
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: MediaQuery(
                    data: media.copyWith(
                      padding: media.padding.copyWith(top: 0),
                      viewPadding: media.viewPadding.copyWith(top: 0),
                    ),
                    child: DragTarget<int>(
                      // §832: drag a tab into the content
                      // to activate split view with it.
                      onAcceptWithDetails: (details) {
                        final WorkspaceTabSpec dropped = details.data == 0
                            ? WorkspaceTabSpec(
                                mode: settings.drawerMode.value,
                                identityId: settings.identity.value,
                              )
                            : specs[details.data - 1];
                        _moveToSplit(settings, dropped);
                      },
                      builder: (context, candidate, rejected) => Stack(
                        children: [
                          IndexedStack(
                            index: active,
                            children: [
                              MoveSplitToTabScope(
                                onMove: (mode, identityId, routes) {
                                  _newTab(
                                    settings,
                                    spec: WorkspaceTabSpec(
                                      mode: mode,
                                      identityId: identityId,
                                      route: routes.isEmpty
                                          ? '/'
                                          : routes.first,
                                    ),
                                  );
                                  if (routes.length > 1) {
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                          final NavigatorState? nav = _keyFor(
                                            _ids.last,
                                          ).currentState;
                                          for (final String route
                                              in routes.skip(1)) {
                                            nav?.pushNamed(route);
                                          }
                                        });
                                  }
                                },
                                child: widget.child,
                              ),
                              for (int i = 0; i < specs.length; i++)
                                _tabContent(context, settings, i, specs[i]),
                            ],
                          ),
                          if (candidate.isNotEmpty)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      width: 3,
                                    ),
                                    color: Theme.of(context).colorScheme.primary
                                        .withValues(alpha: 0.08),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    'Drop to open in split view',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// §606: external files dragged from the desktop (Linux
/// GTK drag & drop, see linux/runner). Audio/video files
/// import into Playlist/Multimedia with the shared
/// importer; anything else is rejected honestly.
class ExternalDropHandler extends StatefulWidget {
  const ExternalDropHandler({super.key, required this.child});

  final Widget child;

  /// Set by the app shell (studio owns the shared
  /// importer, §606/§607); returns the honest result
  /// message to show.
  static Future<String> Function(BuildContext, List<String>)? handler;

  @override
  State<ExternalDropHandler> createState() => _ExternalDropHandlerState();
}

class _ExternalDropHandlerState extends State<ExternalDropHandler> {
  static const MethodChannel _channel = MethodChannel(
    'fluffyhoof/external_drop',
  );

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onFiles' && call.arguments is List) {
        final List<String> paths = [
          for (final Object? path in call.arguments as List)
            if (path is String) path,
        ];
        if (mounted && paths.isNotEmpty) await _import(paths);
      }
    });
  }

  Future<void> _import(List<String> paths) async {
    final handler = ExternalDropHandler.handler;
    if (handler == null) return;
    final String result = await handler(context, paths);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result)));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
