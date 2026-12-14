import 'package:collection/collection.dart';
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
