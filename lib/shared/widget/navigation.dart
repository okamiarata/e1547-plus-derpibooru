import 'package:collection/collection.dart';
import 'package:e1547/shared/data/nsfw_switch.dart';
import 'package:e1547/shared/widget/skeletons.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class RouterDrawerDestination {
  const RouterDrawerDestination({
    required this.path,
    required this.builder,
    this.unique = false,
  });

  final String path;
  final WidgetBuilder builder;
  final bool unique;
}

typedef RouterDrawerSettingCallback = bool Function(BuildContext context);

/// Resets the stack to [path] with Home (`/`) underneath it.
///
/// A section opened as the only route is a trap: its close
/// button cannot pop and the Android back button leaves the
/// app instead of returning anywhere (the failed Profile page
/// did exactly this). Keeping Home beneath every reset target
/// makes back/close land on Home, like a pushed section.
void resetNavigatorTo(NavigatorState navigator, String path) {
  navigator.pushNamedAndRemoveUntil('/', (_) => false);
  if (path != '/') {
    navigator.pushNamed(path);
  }
}

class NamedRouterDrawerDestination<T extends Widget>
    extends RouterDrawerDestination {
  const NamedRouterDrawerDestination({
    required this.name,
    this.icon,
    this.group,
    this.groupBuilder,
    this.visible,
    this.enabled,
    required super.path,
    required T Function(BuildContext context) builder,
    super.unique,
  }) : super(builder: builder);

  final String name;
  final RouterDrawerSettingCallback? visible;
  final RouterDrawerSettingCallback? enabled;
  final Widget? icon;
  final String? group;

  /// Per-mode divider group for entries shared between
  /// drawer modes (Home/Search/Timeline sit in different
  /// sections in Gallery §325 and Creator §326). Falls back
  /// to [group] when null.
  final String? Function(BuildContext context)? groupBuilder;

  String? groupFor(BuildContext context) =>
      groupBuilder?.call(context) ?? group;
}

class RouterDrawerController extends ChangeNotifier {
  RouterDrawerController({required this.destinations, this.drawerHeader}) {
    routes = {for (final e in destinations) e.path: e.builder};
  }

  List<RouterDrawerDestination> destinations;
  late Map<String, WidgetBuilder> routes;

  final WidgetBuilder? drawerHeader;

  String? _drawerSelection;

  String? get drawerSelection => _drawerSelection;

  /// Rebuilds the drawer. Destinations decide their visibility from
  /// settings (see [NamedRouterDrawerDestination.visible]), and the
  /// controller itself does not watch those settings — so whoever
  /// changes such a setting calls this to refresh the menu.
  void refresh() => notifyListeners();

  /// Replaces destinations when user-created categories change.
  /// Routes are rebuilt with the drawer so a new category is both
  /// visible and navigable without restarting the app.
  void updateDestinations(List<RouterDrawerDestination> next) {
    final List<String> currentPaths = destinations
        .map((destination) => destination.path)
        .toList();
    final List<String> nextPaths = next
        .map((destination) => destination.path)
        .toList();
    if (currentPaths.length == nextPaths.length &&
        currentPaths.asMap().entries.every(
          (entry) => entry.value == nextPaths[entry.key],
        )) {
      return;
    }
    destinations = next;
    routes = {for (final e in destinations) e.path: e.builder};
    notifyListeners();
  }

  void setDrawerSelection<T extends Widget>() {
    NamedRouterDrawerDestination? target = destinations
        .whereType<NamedRouterDrawerDestination<T>>()
        .firstWhereOrNull((e) => e.unique);
    if (target != null && _drawerSelection != target.path) {
      _drawerSelection = target.path;
      WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
    }
  }

  /// Selects the drawer entry for [path]. [setDrawerSelection]
  /// cannot do this: it looks a destination up by the widget type
  /// it builds, and several routes can build the same page — the
  /// feeds categories all build `FeedsPage`, the feeds search
  /// opens on two tabs. Pages that one destination type opens
  /// through several routes call this with their own route name
  /// instead. Unknown paths are ignored.
  void setDrawerSelectionPath(String path) {
    if (!destinations.any((destination) => destination.path == path)) return;
    if (_drawerSelection != path) {
      _drawerSelection = path;
      WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
    }
  }
}

class NavigationProvider
    extends ChangeNotifierProvider<RouterDrawerController> {
  NavigationProvider({
    super.key,
    required List<RouterDrawerDestination> destinations,
    WidgetBuilder? drawerHeader,
    super.child,
    super.builder,
  }) : super(
         create: (context) => RouterDrawerController(
           destinations: destinations,
           drawerHeader: drawerHeader,
         ),
       );
}

class RouterDrawer extends StatelessWidget {
  const RouterDrawer({super.key});

  List<NamedRouterDrawerDestination> getDrawerDestinations(
    List<RouterDrawerDestination> destinations,
  ) {
    return destinations
        .whereType<NamedRouterDrawerDestination>()
        .toList()
        .cast<NamedRouterDrawerDestination>();
  }

  @override
  Widget build(BuildContext context) {
    final RouterDrawerController controller = context
        .watch<RouterDrawerController>();

    List<Widget> children = [];
    if (controller.drawerHeader != null) {
      children.add(controller.drawerHeader!(context));
    }
    // §359/§360: switching collapsed mode only happens from
    // this expanded form (or Settings), never from the rail:
    // the rail hamburger just opens this menu as overlay.
    children.add(
      ValueListenableBuilder<bool>(
        valueListenable: drawerCollapsedSwitch,
        builder: (context, collapsed, _) => ListTile(
          leading: Icon(collapsed ? Icons.chevron_right : Icons.chevron_left),
          title: Text(collapsed ? 'Expand menu' : 'Collapse menu'),
          subtitle: Text(
            collapsed ? 'Full menu with text' : 'Icon rail without text',
          ),
          onTap: () {
            setDrawerCollapsed?.call(!collapsed);
            Scaffold.maybeOf(context)?.closeDrawer();
          },
        ),
      ),
    );

    List<NamedRouterDrawerDestination> destinations = getDrawerDestinations(
      controller.destinations,
    );

    String? currentGroup = destinations.first.groupFor(context);

    for (final destination in destinations) {
      if (!(destination.visible?.call(context) ?? true)) {
        continue;
      }
      final String? group = destination.groupFor(context);
      if (group != currentGroup) {
        currentGroup = group;
        children.add(const Divider());
      }
      children.add(
        ListTile(
          enabled: destination.enabled?.call(context) ?? true,
          selected: destination.path == controller.drawerSelection,
          title: Text(destination.name),
          leading: destination.icon,
          onTap: destination.unique
              ? () => resetNavigatorTo(Navigator.of(context), destination.path)
              : () {
                  Scaffold.maybeOf(context)?.closeDrawer();
                  Navigator.of(context).pushNamed(destination.path);
                },
        ),
      );
    }

    // The drawer is local chrome (user header, sections):
    // a page skeleton (profile loading, §132 BOOTH) must
    // never skeletonize it — it paints immediately even
    // while the page read is still running or fails.
    return Skeleton.keep(
      child: Drawer(
        child: PrimaryScrollController(
          controller: ScrollController(),
          child: ListView(children: children),
        ),
      ),
    );
  }
}

/// §359/§360: the collapsed menu — an icon-only rail beside
/// the content, never over it: the app layout reserves this
/// width and hands the content only the remaining width
/// (MediaQuery included), so grids, FAB and pages adapt.
/// Same destinations, order, blocks and modes as the full
/// drawer (same visibility callbacks), no text. Tap
/// navigates exactly like the drawer; tooltip/long-press
/// shows the name. The hamburger at the top opens the full
/// expanded menu as overlay without leaving collapsed mode:
/// switching modes only happens from the expanded form
/// (Collapse menu tile) or Settings, never from the rail.
/// On phones the rail is thin (48) with smaller
/// icons (20) while keeping 48dp tap targets; wider
/// screens keep the normal 64 rail with 24 icons.
class RouterDrawerRail extends StatelessWidget {
  const RouterDrawerRail({super.key, required this.navigatorKey});

  final GlobalKey<NavigatorState> navigatorKey;

  static const double width = 64;
  static const double compactWidth = 48;
  static const double compactBreakpoint = 600;

  static bool isCompact(double screenWidth) => screenWidth < compactBreakpoint;

  static double widthForWidth(double screenWidth) =>
      isCompact(screenWidth) ? compactWidth : width;

  static double iconSizeForWidth(double screenWidth) =>
      isCompact(screenWidth) ? 20 : 24;

  @override
  Widget build(BuildContext context) {
    final RouterDrawerController controller = context
        .watch<RouterDrawerController>();
    final ColorScheme colors = Theme.of(context).colorScheme;
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double railWidth = widthForWidth(screenWidth);
    final double iconSize = iconSizeForWidth(screenWidth);
    // 48dp minimum tap target even on the thin phone rail:
    // the button fills the rail width and stays 48 tall.
    const BoxConstraints tapTarget = BoxConstraints(
      minWidth: compactWidth,
      minHeight: 48,
    );
    final List<Widget> children = [
      Tooltip(
        message: 'Open menu',
        child: IconButton(
          icon: const Icon(Icons.menu),
          iconSize: iconSize,
          constraints: tapTarget,
          padding: EdgeInsets.zero,
          onPressed: _openExpandedMenu,
        ),
      ),
      const Divider(),
    ];
    String? currentGroup;
    bool first = true;
    for (final NamedRouterDrawerDestination destination
        in controller.destinations.whereType<NamedRouterDrawerDestination>()) {
      if (!(destination.visible?.call(context) ?? true)) continue;
      final String? group = destination.groupFor(context);
      if (!first && group != currentGroup) {
        children.add(const Divider());
      }
      first = false;
      currentGroup = group;
      final bool selected = destination.path == controller.drawerSelection;
      final bool enabled = destination.enabled?.call(context) ?? true;
      children.add(
        Tooltip(
          message: destination.name,
          child: IconButton(
            icon: IconTheme(
              data: IconThemeData(size: iconSize),
              child: destination.icon ?? const Icon(Icons.circle_outlined),
            ),
            iconSize: iconSize,
            constraints: tapTarget,
            padding: EdgeInsets.zero,
            color: selected ? colors.primary : null,
            style: selected
                ? IconButton.styleFrom(
                    backgroundColor: colors.primary.withValues(alpha: 0.16),
                  )
                : null,
            onPressed: !enabled
                ? null
                : () {
                    final NavigatorState? navigator = navigatorKey.currentState;
                    if (navigator == null) return;
                    if (destination.unique) {
                      resetNavigatorTo(navigator, destination.path);
                    } else {
                      navigator.pushNamed(destination.path);
                    }
                  },
          ),
        ),
      );
    }
    return Skeleton.keep(
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        child: SizedBox(
          width: railWidth,
          child: SafeArea(
            child: PrimaryScrollController(
              controller: ScrollController(),
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Opens the full expanded menu (the current page drawer)
  /// as overlay, staying in collapsed mode. The rail lives
  /// beside the Navigator, so the visible page Scaffold is
  /// found by walking its element tree; the last Scaffold
  /// with a drawer is the topmost route.
  void _openExpandedMenu() {
    final BuildContext? navigatorContext = navigatorKey.currentContext;
    if (navigatorContext == null) return;
    ScaffoldState? target;
    void visit(Element element) {
      if (element is StatefulElement && element.state is ScaffoldState) {
        final ScaffoldState state = element.state as ScaffoldState;
        if (state.hasDrawer) target = state;
      }
      element.visitChildren(visit);
    }

    (navigatorContext as Element).visitChildren(visit);
    target?.openDrawer();
  }
}

/// Whether [route] is a drawer section: the root route, or a
/// named destination route. Sections reset from the drawer now
/// sit above Home (see [resetNavigatorTo]), so `isFirst` alone
/// no longer identifies them and the drawer highlight stayed
/// on Home.
bool _isDrawerSection(BuildContext context, ModalRoute<dynamic> route) {
  // Only the visible section owns the selection: Home beneath a
  // reset section must not reclaim it on every rebuild.
  if (!route.isCurrent) return false;
  if (route.isFirst) return true;
  final RouterDrawerController? controller = context
      .read<RouterDrawerController?>();
  return controller?.destinations.any(
        (destination) => destination.path == route.settings.name,
      ) ??
      false;
}

void _selectDrawerForRoute<T extends Widget>(BuildContext context) {
  final ModalRoute<dynamic>? route = ModalRoute.of(context);
  if (route == null || !_isDrawerSection(context, route)) return;
  final RouterDrawerController? controller = context
      .read<RouterDrawerController?>();
  if (controller == null) return;
  // Derive from the actual route first: Home/Search/Timeline
  // builders switch per mode, so their destination type is
  // Widget and a type lookup never finds them (drawer stayed
  // on Hot after navigating Home).
  final String? name = route.settings.name;
  if (name != null && controller.destinations.any((d) => d.path == name)) {
    controller.setDrawerSelectionPath(name);
  } else if (route.isFirst) {
    controller.setDrawerSelectionPath('/');
  } else {
    controller.setDrawerSelection<T>();
  }
}

mixin RouterDrawerEntryWidget<T extends StatefulWidget> on State<T> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _selectDrawerForRoute<T>(context);
  }
}

class RouterDrawerEntry<T extends Widget> extends StatefulWidget {
  const RouterDrawerEntry({super.key, required this.child});

  final Widget child;

  @override
  State<RouterDrawerEntry<T>> createState() => _RouterDrawerEntryState<T>();
}

class _RouterDrawerEntryState<T extends Widget>
    extends State<RouterDrawerEntry<T>> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _selectDrawerForRoute<T>(context);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _selectDrawerForRoute<T>(context);
    });
    return widget.child;
  }
}

class AnyRouteObserver extends RouteObserver<Route<Object?>> {}

class DefaultRouteObserver extends Provider<AnyRouteObserver> {
  DefaultRouteObserver({super.key, super.child})
    : super(create: (context) => AnyRouteObserver());
}

mixin DefaultRouteAware<T extends StatefulWidget> on State<T>
    implements RouteAware {
  AnyRouteObserver? _routeObserver;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeObserver?.unsubscribe(this);
    _routeObserver = context.watch<AnyRouteObserver>();
    _routeObserver!.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void reassemble() {
    super.reassemble();
    _routeObserver?.unsubscribe(this);
    _routeObserver = context.read<AnyRouteObserver>();
    _routeObserver!.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void dispose() {
    _routeObserver?.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPopNext() {}

  @override
  void didPush() {}

  @override
  void didPop() {}

  @override
  void didPushNext() {}
}
