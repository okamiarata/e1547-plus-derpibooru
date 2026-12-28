import 'dart:async';

import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/data/desktop.dart';
import 'package:e1547/shared/data/l10n.dart';
import 'package:e1547/shared/data/nsfw_switch.dart';
import 'package:e1547/shared/widget/click_activator.dart';
import 'package:e1547/shared/widget/skeletons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

/// §441 (Okami 2026-12-15): menus always take preference
/// over content. Every modal menu — source sheets, bottom
/// sheets, dialogs, popup/dropdown menus, all of them
/// [PopupRoute]s — counts here while open, on the primary
/// Navigator and the split-view secondary alike. The
/// app-shell playback bar rides over the Navigator, so it
/// steps aside while any menu is open (like it already did
/// for the drawer, §386) instead of covering the menu's
/// bottom rows; playback continues underneath.
final ValueNotifier<int> modalMenuCount = ValueNotifier<int>(0);

/// §605: a mode icon is being dragged out of the menu.
/// While true the hover-collapse and the tap-outside
/// overlay step aside, or the menu unrolls/rolls under
/// the drag and the drop target never receives it.
final ValueNotifier<bool> splitModeDragActive = ValueNotifier<bool>(false);

/// §453: fullscreen hides the menu too. While a fullscreen
/// frame is hidden (immersive, tap to show), the collapsed
/// rail steps aside completely and the content takes the
/// full width; tapping the fullscreen content shows the
/// frame — and the menu — again. Counted, so nested
/// fullscreen pages cannot unhide each other.
final ValueNotifier<int> fullscreenMenuHiddenCount = ValueNotifier<int>(0);

/// §1057 (Okami 2026-12-25 22:24 CST Android expandido:
/// «La barra de reproduccion de abajo sigue mostrando
/// un blur diferente que el del fondo en vez de usar
/// el mismo»): true while the expanded/fullscreen
/// stage lives. The bar reserve §971 then ends the
/// content ABOVE the bar, so §987 painted a second
/// blur copy inside the bar — cropped to the bar box
/// at 0.6 opacity, a different blur than the stage's.
/// While expanded the reserve is zero instead: the
/// stage's ONE general blur (§951) runs the whole
/// content height behind the transparent bar, and
/// the stage itself reserves the bar height for its
/// frame so controls never cover subtitles (§904).
final ValueNotifier<bool> playbackStageExpanded = ValueNotifier<bool>(false);

/// §799 (Okami 2026-12-20: «El menu de la app
/// desaparecio» after Anikoto fullscreen): one owner's
/// hold on the hidden menu. Owners used to write the
/// counter absolutely (= 1 / = 0) while the detail frame
/// counted, so the two clobbered each other and a hold
/// could survive leaving fullscreen — rail hidden by
/// the count, app-bar hamburger suppressed by collapsed
/// mode, no menu at all. Every owner now holds/releases
/// through this, and releasing twice is a no-op.
class FullscreenMenuHide {
  bool _held = false;

  bool get held => _held;

  /// §880 (Okami 2026-12-21: «Cuando salgo de la
  /// pantalla completa el menu colapsado no vuelve»,
  /// Twitch Home with no rail and no hamburger): the
  /// count is derived from the live owners, never
  /// incremented/decremented by hand. A reset used to
  /// zero the count while owners still believed they
  /// held it, so later set/release pairs drifted and
  /// a hold could outlive fullscreen; deriving the
  /// count (and clearing every owner on reset) makes
  /// that drift impossible.
  static final Set<FullscreenMenuHide> _owners = <FullscreenMenuHide>{};

  static void _syncCount() {
    fullscreenMenuHiddenCount.value = _owners
        .where((owner) => owner._held)
        .length;
  }

  void set(bool hide) {
    if (hide == _held) return;
    _held = hide;
    if (hide) {
      _owners.add(this);
    } else {
      _owners.remove(this);
    }
    _syncCount();
  }

  void release() => set(false);

  static void resetAll() {
    for (final FullscreenMenuHide owner in _owners) {
      owner._held = false;
    }
    _owners.clear();
    _syncCount();
  }
}

/// §910 (Okami 2026-12-22: «Aun se desaparece el menu
/// colapsado al usar pantalla completa»): whether a
/// fullscreen surface in this panel may hide the one
/// collapsed menu. The count is global, so a fullscreen
/// page in the split-view secondary panel — which owns
/// its overlay drawer and never carried the rail —
/// hid the PRIMARY panel's rail (and every tab's bar)
/// while its own panel stayed put. Only the panel that
/// carries the inline menu (primary, or a workspace tab
/// §740) may hide it; the secondary panel's fullscreen
/// stays inside its panel.
bool fullscreenMenuHideApplies(BuildContext context) {
  final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
  return !((scope?.isSecondaryPanel ?? false) &&
      !(scope?.hasInlineMenu ?? false));
}

/// §799 safety net: a normal page whose menu is hidden
/// only by a stale fullscreen hold gets its hamburger
/// back (see getLeadingConfiguration); tapping it
/// clears the stale hold and unrolls the one menu.
/// §880: clearing also releases every owner, so no
/// owner can resurrect or strand the count afterwards.
void resetFullscreenMenuHidden() {
  FullscreenMenuHide.resetAll();
}

/// §880: safety hamburger for plain-AppBar pages
/// (Streaming browse, Multimedia gallery): in
/// collapsed mode they get no drawer (the rail owns
/// the menu, §459) and no DefaultAppBar safety
/// leading, so a fullscreen hold that outlived
/// fullscreen left them with no menu at all. While
/// such a hold is active this shows the ☰; tapping
/// it clears the hold and unrolls the one menu.
/// Otherwise it renders nothing — wrap the AppBar in
/// a ListenableBuilder over [drawerCollapsedSwitch]
/// and [fullscreenMenuHiddenCount] and pass this as
/// leading only while [fullscreenMenuSafetyActive].
/// §933 (Okami 2026-12-23: «sigue pasando lo de que
/// si hay pantalla completa en la app desaparece el
/// menu colapsado», third report after §880/§910):
/// the collapsed rail no longer hides for fullscreen
/// at all — it stays present in and after fullscreen
/// (menu always, above content and player), so the
/// safety hamburger would only duplicate the rail's
/// own ☰. The hold now only drives the immersive
/// playback bar (§603), never the menu.
bool get fullscreenMenuSafetyActive => false;

class FullscreenMenuSafetyButton extends StatelessWidget {
  const FullscreenMenuSafetyButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.menu),
    tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
    onPressed: () {
      resetFullscreenMenuHidden();
      drawerExpandedSwitch.value = true;
    },
  );
}

/// §912 (Okami 2026-12-22 00:52 CST probando §901
/// desktop, HentaiLa ya integrado: «al ponerlo en
/// pantall completa no hay boton para salir de
/// pantalla completa, ni usando esc. Si sirve usar
/// el scroll»): the one exit every app-fullscreen
/// surface shares. The frame/bar start hidden
/// (immersive, §453) and only a tap brought them
/// back — on desktop moving the mouse, the gesture
/// every player answers, revealed nothing, so no
/// exit button ever painted; and Esc lived only in
/// the shell's WindowShortcuts, which pops the
/// ROOT navigator and needs a focused descendant:
/// a fullscreen page in a workspace tab / split
/// panel, or with focus lost to the hidden frame,
/// never heard it. This scope wraps the fullscreen
/// page itself: mouse move and wheel reveal the
/// controls through [onReveal] (the surface's own
/// frame/bar show + auto-hide), Esc exits through
/// [onExit] — by default popping THIS page's
/// navigator, whichever panel/tab owns it — and
/// [showExitButton] paints the exit button for the
/// bare fullscreen surfaces that carry no frame or
/// bar of their own. Tap behaviour is untouched:
/// the listener never consumes pointers, so
/// tap-pause, drag-dismiss and the embed's own
/// controls keep working exactly as before.
class FullscreenExitScope extends StatefulWidget {
  const FullscreenExitScope({
    super.key,
    required this.child,
    this.onReveal,
    this.onExit,
    this.showExitButton = false,
  });

  final Widget child;

  /// Mouse move / wheel over the fullscreen page:
  /// show the frame/bar again (and let the surface
  /// reschedule its own auto-hide).
  final VoidCallback? onReveal;

  /// Esc (and the exit button): leave fullscreen.
  /// Defaults to popping this page's own navigator.
  final VoidCallback? onExit;

  /// Paint a visible fullscreen-exit button in the
  /// top-left corner, for fullscreen surfaces with
  /// no frame app bar or playback bar to reveal.
  final bool showExitButton;

  @override
  State<FullscreenExitScope> createState() => _FullscreenExitScopeState();
}

class _FullscreenExitScopeState extends State<FullscreenExitScope> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'fullscreen-exit');

  /// §1129: last hover position that revealed. A
  /// layout shift under a stationary cursor (the
  /// video growing when the interface hides) can
  /// synthesize hover at the SAME position; that is
  /// not the user moving the mouse and must not
  /// reveal what just hid.
  Offset? _lastHoverPosition;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _exit() {
    final VoidCallback? onExit = widget.onExit;
    if (onExit != null) {
      onExit();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _exit},
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: MouseRegion(
          // §912: desktop reveal — moving the mouse
          // over the fullscreen video brings the
          // frame/bar (and their exit buttons) back,
          // like every desktop player. Touch never
          // hovers, so mobile immersive is unchanged.
          // §1129: only a real move reveals — hover
          // synthesized at the same position by the
          // hide's own layout shift does not.
          onHover: (event) {
            if (event.position == _lastHoverPosition) return;
            _lastHoverPosition = event.position;
            widget.onReveal?.call();
          },
          child: Listener(
            // §912: the wheel reveals too («Si sirve
            // usar el scroll») without consuming it.
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                widget.onReveal?.call();
              }
            },
            // §912: clicking the fullscreen content
            // reclaims keyboard focus, so Esc keeps
            // working after the bar/frame controls
            // (outside this route) took it. The
            // pointer itself is never consumed.
            onPointerDown: (_) {
              if (!_focusNode.hasFocus) {
                _focusNode.requestFocus();
              }
            },
            child: widget.showExitButton
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      widget.child,
                      Positioned(
                        left: 8,
                        top: 8,
                        child: SafeArea(
                          child: Card(
                            elevation: 0,
                            color: Colors.black26,
                            child: IconButton(
                              icon: const Icon(
                                Icons.fullscreen_exit,
                                color: Colors.white,
                              ),
                              tooltip: 'Exit fullscreen',
                              onPressed: _exit,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : widget.child,
          ),
        ),
      ),
    );
  }
}

/// §496 (Okami 2026-12-15): measured height of the
/// app-shell playback bar while it is on screen (0 when
/// nothing plays). The bar overlays the Navigator, so
/// scrollable content needs this much extra bottom
/// padding to scroll its last rows (Sources in the post
/// detail) clear above the bar instead of ending hidden
/// underneath it, and floating buttons sit just above
/// the bar. Bodies end just above the bar, so content
/// slides until it is above the player and no part
/// stays covered. The bar reports its real height
/// (title row + seek row + safe area) through
/// [PlaybackBarHeightReporter]; a fixed guess was the
/// §495 bug (80dp reserved, ~135dp bar).
final ValueNotifier<double> playbackBarHeight = ValueNotifier<double>(0);

/// Gap kept between the top of the playback bar and the
/// content/buttons resting above it.
const double playbackBarGap = 16;

/// Bottom padding scrollable content needs so its end
/// rests [playbackBarGap] above the playback bar.
/// §615: the app shell reserves the bar's real height
/// (see [PlaybackShellPadding]), so pages already end
/// above the bar; inner insets must not double-pad.
double get playbackBottomInset => 0;

/// Rebuilds [builder] with the current
/// [playbackBottomInset] whenever the bar appears,
/// changes height or stops.
class PlaybackBottomInsetBuilder extends StatelessWidget {
  const PlaybackBottomInsetBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, double inset) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: playbackBarHeight,
    builder: (context, _, _) => builder(context, playbackBottomInset),
  );
}

/// Wraps [child] (the playback bar itself) and reports
/// its laid-out height into [playbackBarHeight]. Hiding
/// temporarily (menu/modal above the player, §441) does
/// not reset the inset, so the page behind does not jump;
/// stopping playback resets it explicitly.
class PlaybackBarHeightReporter extends StatefulWidget {
  const PlaybackBarHeightReporter({
    super.key,
    required this.child,
    this.heightNotifier,
  });

  final Widget child;

  /// §653: per-panel/tab bar height; defaults to the
  /// primary shell's [playbackBarHeight].
  final ValueNotifier<double>? heightNotifier;

  @override
  State<PlaybackBarHeightReporter> createState() =>
      _PlaybackBarHeightReporterState();
}

class _PlaybackBarHeightReporterState extends State<PlaybackBarHeightReporter> {
  void _report() {
    if (!mounted) return;
    final double height = context.size?.height ?? 0;
    final ValueNotifier<double> target =
        widget.heightNotifier ?? playbackBarHeight;
    if (height > 0 && (target.value - height).abs() > 0.5) {
      target.value = height;
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    return widget.child;
  }
}

/// Ends a plain-Scaffold body just above the playback
/// bar (comic/pool readers, §496): the last page can
/// scroll/slide fully clear above the player instead of
/// ending covered underneath it. Zero padding while no
/// player is open.
/// §615: real bottom limit. The whole app (menu,
/// split, tabs, every section incl. plain-Scaffold
/// Journal/Notes/Downloads) ends exactly above the
/// open playback bar's dynamic height; closing the bar
/// leaves no gap.
class PlaybackShellPadding extends StatelessWidget {
  const PlaybackShellPadding({
    super.key,
    required this.child,
    this.heightNotifier,
  });

  final Widget child;

  /// §653: reserve only this panel/tab's own bar height.
  final ValueNotifier<double>? heightNotifier;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      heightNotifier ?? playbackBarHeight,
      fullscreenMenuHiddenCount,
      drawerExpandedSwitch,
      modalMenuCount,
      playbackStageExpanded,
    ]),
    builder: (context, _) {
      // Bar hidden behind menu/fullscreen: no gap.
      // §633: a modal menu keeps the bar (and its
      // reserved height) painted underneath, so no
      // black strip or jump when options open/close.
      final bool hidden =
          fullscreenMenuHiddenCount.value > 0 ||
          drawerExpandedSwitch.value ||
          // §1057: expanded stage runs behind the bar.
          playbackStageExpanded.value;
      return Padding(
        padding: EdgeInsets.only(
          bottom: hidden ? 0 : (heightNotifier ?? playbackBarHeight).value,
        ),
        child: child,
      );
    },
  );
}

/// §971: bar-height reserve for a shell whose child
/// carries the inline menu. The menu layout pads
/// only its content by this height; the menu itself
/// keeps the full height beside the bar (the bar
/// lives in the content area only, §947/§968).
class PlaybackBarHeightScope extends InheritedWidget {
  const PlaybackBarHeightScope({
    super.key,
    required this.heightNotifier,
    required super.child,
  });

  final ValueNotifier<double> heightNotifier;

  static ValueNotifier<double>? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PlaybackBarHeightScope>()
      ?.heightNotifier;

  @override
  bool updateShouldNotify(PlaybackBarHeightScope oldWidget) =>
      heightNotifier != oldWidget.heightNotifier;
}

/// §987 (Okami 2026-12-24 16:37 CST flechita:
/// «sale recortado del lado izquierdo»): marks the
/// Navigator/content subtree the menu layout already
/// inset beside the rail (and above the playback
/// bar reserve §971). Routes pushed inside it are
/// already in the content area; the expanded stage
/// §968 inset itself by the rail again, shifting
/// right, cropping the left of the cover/frame and
/// leaving a black strip where the one blur should
/// run. The bar itself lives outside this scope
/// (shell Stack over the whole panel) and keeps
/// its §947/§968 inset.
class PlaybackContentAreaScope extends InheritedWidget {
  const PlaybackContentAreaScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlaybackContentAreaScope>() !=
      null;

  @override
  bool updateShouldNotify(PlaybackContentAreaScope oldWidget) => false;
}

class PlaybackBodyPadding extends StatelessWidget {
  const PlaybackBodyPadding({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => PlaybackBottomInsetBuilder(
    builder: (context, inset) => Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: child,
    ),
  );
}

/// Pads a floating button up so it rests just above the
/// playback bar (plain Scaffolds that do not go through
/// AdaptiveScaffold). The Scaffold's own FAB margin is
/// the gap, so only the bar height is added.
class PlaybackFabPadding extends StatelessWidget {
  const PlaybackFabPadding({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => PlaybackBottomInsetBuilder(
    builder: (context, inset) => Padding(
      padding: EdgeInsets.only(bottom: inset <= 0 ? 0 : inset - playbackBarGap),
      child: child,
    ),
  );
}

class ModalMenuObserver extends NavigatorObserver {
  final Set<Route<dynamic>> _open = {};

  void _sync() => modalMenuCount.value = _allOpen.length;

  static final Set<Route<dynamic>> _allOpen = {};

  void _add(Route<dynamic>? route) {
    if (route is PopupRoute && _open.add(route)) {
      _allOpen.add(route);
      _sync();
    }
  }

  void _remove(Route<dynamic>? route) {
    if (route != null && _open.remove(route)) {
      _allOpen.remove(route);
      _sync();
    }
  }

  /// §1077 (Okami 2026-12-26 11:28 CST PC, Anikoto):
  /// «Ninguno de los controles de la barra de
  /// reproducción funciona». A PopupRoute whose
  /// Navigator was disposed (tab/panel switch with a
  /// menu up) never fires didPop/didRemove, so the
  /// count stayed > 0 forever and the whole playback
  /// bar sat in IgnorePointer (§633) — only the §731/
  /// §1076 overlay flechita + X still took taps.
  /// Prune routes that are no longer active on a live
  /// Navigator; a genuinely open modal is active and
  /// keeps the bar yielding taps as before.
  static void pruneStale() {
    final int before = _allOpen.length;
    _allOpen.removeWhere(
      (Route<dynamic> route) =>
          !route.isActive || route.navigator?.mounted != true,
    );
    if (_allOpen.length != before) {
      modalMenuCount.value = _allOpen.length;
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _remove(oldRoute);
    _add(newRoute);
  }
}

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

/// §684 (Okami 2026-12-18): the same Home-beneath shape for
/// a Navigator that STARTS on a section. Restoring the last
/// screen (§468) or opening a workspace tab on its saved
/// route used that route as the only initial route, so the
/// Android back button had nothing to pop and closed the
/// app from Streaming instead of returning. Initial routes
/// now stack Home beneath the section, exactly like
/// [resetNavigatorTo]; Home itself stays a single route, so
/// back from Home still leaves the app as expected.
/// Detail/fullscreen/menu routes are pushed above this
/// stack and keep popping first, unchanged.
List<Route<dynamic>> initialRoutesWithHome(
  String route,
  Map<String, WidgetBuilder> routes, {
  WidgetBuilder? unknownBuilder,
}) {
  Route<dynamic> page(String name) {
    final WidgetBuilder? builder = routes[name] ?? unknownBuilder;
    return MaterialPageRoute<dynamic>(
      settings: RouteSettings(name: name),
      builder: builder ?? (_) => const Scaffold(body: SizedBox.shrink()),
    );
  }

  if (route == '/') return [page('/')];
  return [page('/'), page(route)];
}

/// §418: the one menu (rail + unrolled form) lives in
/// MaterialApp's builder, ABOVE the Navigator, so widgets
/// inside it have no Navigator ancestor: Navigator.of
/// throws and taps (rail profile photo, header identity,
/// mode switcher, session warnings) silently did nothing
/// on Okami's phone. The menu exposes its real Navigator
/// through this scope; menu children navigate through
/// [maybeOf], which falls back to the ambient Navigator
/// in the normal overlay drawer.
class MenuNavigatorScope extends InheritedWidget {
  const MenuNavigatorScope({
    super.key,
    required this.navigatorKey,
    required super.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;

  static NavigatorState? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MenuNavigatorScope>()
          ?.navigatorKey
          .currentState ??
      Navigator.maybeOf(context);

  @override
  bool updateShouldNotify(MenuNavigatorScope oldWidget) =>
      navigatorKey != oldWidget.navigatorKey;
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
  RouterDrawerController({
    required this.destinations,
    this.drawerHeader,
    this.drawerRailAvatar,
  }) {
    routes = {for (final e in destinations) e.path: e.builder};
  }

  List<RouterDrawerDestination> destinations;
  late Map<String, WidgetBuilder> routes;

  final WidgetBuilder? drawerHeader;

  /// §402: profile photo shown in the collapsed rail, under
  /// the hamburger (the full header only fits unrolled).
  final WidgetBuilder? drawerRailAvatar;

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
    // §397: several destinations can build the same page type
    // (PlaylistPage is Music/Video/Radio/Streaming/Favourites/
    // History/Watch Later; NewSubmissionsPage backs many
    // sections). A type lookup then picks the first — the menu
    // marked New Submissions while Radio was open (Okami,
    // 2026-12-14). Only trust the type when it is unambiguous;
    // exact routes (DrawerSelectionObserver) decide otherwise.
    final List<NamedRouterDrawerDestination<T>> matches = destinations
        .whereType<NamedRouterDrawerDestination<T>>()
        .where((e) => e.unique)
        .toList();
    NamedRouterDrawerDestination? target = matches.length == 1
        ? matches.single
        : null;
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

/// §397: keeps the menu highlight on the exact current route.
/// Selection used to depend on each page announcing itself
/// (RouterDrawerEntry), and pages that never did — PlaylistPage
/// behind Music/Video/Radio/Streaming/Favourites/History/Watch
/// Later — left the previous section marked (New Submissions
/// while Radio was open, Okami 2026-12-14). The observer reads
/// the top route name on every push/pop/replace/remove: an exact
/// destination path selects itself, Home selects Home, and an
/// unnamed pushed page (detail, editor) keeps its section.
class DrawerSelectionObserver extends NavigatorObserver {
  DrawerSelectionObserver({this.onDestinationRoute});

  /// §468: called with the exact destination route now on
  /// top, so the last screen can be stored for restore.
  final ValueChanged<String>? onDestinationRoute;

  void _sync(Route<dynamic>? route) {
    final BuildContext? context = navigator?.context;
    if (context == null || route == null) return;
    final RouterDrawerController? controller = context
        .read<RouterDrawerController?>();
    if (controller == null) return;
    final String? name = route.settings.name;
    if (name == null) return;
    if (controller.destinations.any((d) => d.path == name)) {
      controller.setDrawerSelectionPath(name);
      onDestinationRoute?.call(name);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sync(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sync(previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _sync(newRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sync(previousRoute);
}

class NavigationProvider
    extends ChangeNotifierProvider<RouterDrawerController> {
  NavigationProvider({
    super.key,
    required List<RouterDrawerDestination> destinations,
    WidgetBuilder? drawerHeader,
    WidgetBuilder? drawerRailAvatar,
    super.child,
    super.builder,
  }) : super(
         create: (context) => RouterDrawerController(
           destinations: destinations,
           drawerHeader: drawerHeader,
           drawerRailAvatar: drawerRailAvatar,
         ),
       );
}

/// §373: expanded-form children of the ONE menu, shared by
/// the normal overlay drawer (expanded preference) and the
/// inline unrolled form of the collapsed rail. Same header
/// (account, NSFW, mode switcher — mode only changes here),
/// same destinations/order/blocks. [close] returns the
/// collapsed menu to its rail, or closes the overlay drawer.
List<Widget> _expandedMenuChildren(
  BuildContext context,
  RouterDrawerController controller, {
  required NavigatorState? Function() navigator,
  required VoidCallback close,
}) {
  final List<Widget> children = [
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: IconButton(
        icon: const Icon(Icons.menu_open),
        tooltip: context.tr('Close menu'),
        onPressed: close,
      ),
    ),
  ];
  if (controller.drawerHeader != null) {
    children.add(controller.drawerHeader!(context));
  }
  // §394: the split-view button sits BESIDE the collapse
  // menu button (same row), only where split can engage
  // (desktop / large tablet width). It opens the picker:
  // another mode, or the same mode on another source.
  children.add(
    ValueListenableBuilder<bool>(
      valueListenable: drawerCollapsedSwitch,
      builder: (context, collapsed, _) => _collapseSplitRow(
        context,
        collapsed: collapsed,
        close: close,
        onCollapseTap: () {
          // Leaving collapsed mode: the one menu goes back to
          // being the normal drawer, no rail beside content.
          drawerExpandedSwitch.value = false;
          setDrawerCollapsed?.call(!collapsed);
          close();
        },
      ),
    ),
  );
  final List<NamedRouterDrawerDestination> destinations = controller
      .destinations
      .whereType<NamedRouterDrawerDestination>()
      .toList();
  String? currentGroup = destinations.isEmpty
      ? null
      : destinations.first.groupFor(context);
  for (final destination in destinations) {
    if (!(destination.visible?.call(context) ?? true)) continue;
    final String? group = destination.groupFor(context);
    if (group != currentGroup) {
      currentGroup = group;
      children.add(const Divider());
    }
    children.add(
      ListTile(
        enabled: destination.enabled?.call(context) ?? true,
        selected: destination.path == controller.drawerSelection,
        title: Text(context.tr(destination.name)),
        leading: destination.icon,
        onTap: () {
          close();
          final NavigatorState nav = navigator() ?? Navigator.of(context);
          if (destination.unique) {
            resetNavigatorTo(nav, destination.path);
          } else {
            nav.pushNamed(destination.path);
          }
        },
      ),
    );
  }
  return children;
}

/// §394: Collapse/Expand menu tile with the split-view
/// button beside it (same row), only at desktop / large
/// tablet width where split view can engage. The split
/// button opens [showSplitViewPicker]: another mode, or
/// the same mode on another source.
Widget _collapseSplitRow(
  BuildContext context, {
  required bool collapsed,
  required VoidCallback onCollapseTap,
  required VoidCallback close,
  double? iconSize,
}) {
  // §605: button on desktop at any window size (split
  // engages at >=1024); never a dead/error button.
  // §1081: off desktop only where the tabs/windows
  // system is enabled — tablet, never a wide phone.
  final bool wide =
      Theme.of(context).isDesktop || tabsWindowsEnabledForContext(context);
  return Row(
    children: [
      Expanded(
        child: ListTile(
          leading: Icon(
            collapsed ? Icons.chevron_right : Icons.chevron_left,
            size: iconSize,
          ),
          title: Text(collapsed ? 'Expand menu' : 'Collapse menu'),
          subtitle: Text(
            collapsed ? 'Full menu with text' : 'Icon rail without text',
          ),
          onTap: onCollapseTap,
        ),
      ),
      if (wide)
        ValueListenableBuilder<bool>(
          valueListenable: splitViewSwitch,
          builder: (context, split, _) => IconButton(
            key: const ValueKey('split-view-button'),
            tooltip: split ? 'Split view (change or close)' : 'Split view',
            icon: Icon(
              split ? Icons.view_column : Icons.view_column_outlined,
              size: iconSize,
              color: split ? Theme.of(context).colorScheme.primary : null,
            ),
            onPressed: () => showSplitViewPicker(context, close: close),
          ),
        ),
    ],
  );
}

/// §394: split-view picker beside Collapse menu. Choose
/// another mode for the second panel, or the SAME mode on
/// another source: picking the current mode lists the
/// saved sources/accounts and the second panel opens that
/// mode on the chosen source, independent of the primary
/// panel's source.
Future<void> showSplitViewPicker(
  BuildContext context, {
  required VoidCallback close,
  bool initialShowSources = false,
}) async {
  final Settings settings = context.read<Settings>();
  final IdentityClient identities = context.read<IdentityClient>();
  final DrawerMode primaryMode = settings.drawerMode.value;
  bool showSources = initialShowSources;
  void safeClose() {
    try {
      close();
    } on Object {
      // Menu already gone (drawer closed first, §605).
    }
  }

  // §605: the collapsed menu lives OUTSIDE the Navigator
  // (app shell), so showing the sheet from its context
  // threw "no Navigator" and the split button errored on
  // desktop. Show it from the menu's Navigator instead.
  final NavigatorState? pickerNavigator =
      MenuNavigatorScope.maybeOf(context) ??
      Navigator.maybeOf(context, rootNavigator: true);
  final BuildContext sheetHost = pickerNavigator?.overlay?.context ?? context;
  // §605: roll/close the menu first — the shell menu and
  // its tap-outside overlay sit ABOVE the Navigator, so
  // they covered the picker sheet and ate its taps
  // (yellow-! error / dead buttons on desktop).
  safeClose();
  await showModalBottomSheet<void>(
    context: sheetHost,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) {
        void chooseMode(DrawerMode mode) {
          settings.splitViewMode.value = mode;
          settings.splitViewIdentity.value = 0;
          settings.splitViewEnabled.value = true;
          Navigator.of(sheetContext).pop();
          safeClose();
        }

        void chooseSource(Identity identity) {
          settings.splitViewMode.value = primaryMode;
          settings.splitViewIdentity.value = identity.id;
          settings.splitViewEnabled.value = true;
          Navigator.of(sheetContext).pop();
          safeClose();
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: Icon(Icons.view_column_outlined),
                  title: Text(sheetContext.tr('Split view')),
                  subtitle: Text(
                    MediaQuery.sizeOf(sheetContext).width < 1024
                        ? 'Split view engages at window width 1024 or more; your choice is saved'
                        : sheetContext.tr(
                            'Second panel: another mode, or the same mode on another source',
                          ),
                  ),
                ),
                if (settings.splitViewEnabled.value)
                  ListTile(
                    leading: const Icon(Icons.close),
                    title: Text(sheetContext.tr('Close split view')),
                    onTap: () {
                      settings.splitViewEnabled.value = false;
                      Navigator.of(sheetContext).pop();
                      safeClose();
                    },
                  ),
                const Divider(),
                for (final DrawerMode mode in settings.enabledDrawerModes)
                  ListTile(
                    leading: Icon(mode.icon),
                    title: Text(sheetContext.tr(mode.label)),
                    subtitle: Text(
                      mode == primaryMode
                          ? 'Same mode, another source'
                          : 'Open in second panel',
                    ),
                    trailing:
                        settings.splitViewEnabled.value &&
                            settings.effectiveSplitViewMode == mode &&
                            (mode != primaryMode ||
                                settings.splitViewIdentity.value != 0)
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () {
                      if (mode == primaryMode) {
                        setSheetState(() => showSources = true);
                      } else {
                        chooseMode(mode);
                      }
                    },
                  ),
                if (showSources) ...[
                  const Divider(),
                  ListTile(
                    leading: Icon(Icons.swap_horiz),
                    title: Text(sheetContext.tr('Source for second panel')),
                  ),
                  FutureBuilder<List<Identity>>(
                    future: identities.all(),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return ListTile(
                          title: Text(
                            sheetContext.tr('Failed to load sources'),
                          ),
                          subtitle: Text('${snapshot.error}'),
                        );
                      }
                      final List<Identity>? sources = snapshot.data;
                      if (sources == null) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (sources.length < 2) {
                        return ListTile(
                          title: Text(sheetContext.tr('No other source yet')),
                          subtitle: Text(
                            sheetContext.tr(
                              'Add another account / source first, then open it in the second panel',
                            ),
                          ),
                        );
                      }
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final Identity identity in sources)
                            IdentityTile(
                              identity: identity,
                              trailing: identity.id == settings.identity.value
                                  ? Text(sheetContext.tr('Current source'))
                                  : settings.splitViewIdentity.value ==
                                        identity.id
                                  ? const Icon(Icons.check)
                                  : null,
                              onTap: identity.id == settings.identity.value
                                  ? null
                                  : () => chooseSource(identity),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// §459: the Scaffold drawer for a page. In collapsed
/// mode the rail already carries the hamburger, so the
/// page gets NO drawer: a plain AppBar would otherwise
/// imply its own hamburger beside the rail's (duplicated
/// hamburger, Okami 2026-12-15). Expanded preference keeps
/// the normal drawer; the split-view secondary panel
/// keeps its drawer too (its app bar owns that menu).
Widget? routerDrawerFor(BuildContext context) {
  final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
  final bool secondary =
      (scope?.isSecondaryPanel ?? false) && !(scope?.hasInlineMenu ?? false);
  if (drawerCollapsedSwitch.value && !secondary) return null;
  return const RouterDrawer();
}

class RouterDrawer extends StatelessWidget {
  const RouterDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    // §373: in collapsed mode this overlay drawer must never
    // render beside the rail (Okami's two-menus capture). If
    // a plain Scaffold still opens it (edge swipe), unroll
    // the one inline menu instead and close the overlay.
    // §393: the secondary split panel owns its overlay
    // drawer even while the primary menu is collapsed.
    final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
    final bool secondaryPanel =
        (scope?.isSecondaryPanel ?? false) && !(scope?.hasInlineMenu ?? false);
    if (drawerCollapsedSwitch.value && !secondaryPanel) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        drawerExpandedSwitch.value = true;
        Scaffold.maybeOf(context)?.closeDrawer();
      });
      return const SizedBox.shrink();
    }
    final RouterDrawerController controller = context
        .watch<RouterDrawerController>();
    // The drawer is local chrome: a page skeleton must never
    // skeletonize it.
    return Skeleton.keep(
      child: Drawer(
        child: PrimaryScrollController(
          controller: ScrollController(),
          child: ListView(
            children: _expandedMenuChildren(
              context,
              controller,
              navigator: () => Navigator.of(context),
              close: () => Scaffold.maybeOf(context)?.closeDrawer(),
            ),
          ),
        ),
      ),
    );
  }
}

/// §359/§360/§371/§373/§374: collapsed form of the one menu
/// — an icon-only rail beside the content, never over it.
/// Same destinations/order/blocks/modes as the expanded
/// form, no text; tooltip/long-press shows the name; tap
/// navigates. The hamburger unrolls THIS menu inline to
/// the original menu width (see [RouterDrawerMenuLayout]);
/// it never opens a second overlay drawer. Phones: thin 48
/// rail, 20 icons, 48dp tap targets. Tablet/desktop keep a
/// roomier rail and icons that barely shrink (72/24 and
/// 80/26), growing to 26/28 in the expanded form.
class RouterDrawerRail extends StatelessWidget {
  const RouterDrawerRail({super.key, required this.navigatorKey});

  final GlobalKey<NavigatorState> navigatorKey;

  static const double width = 80;
  static const double tabletWidth = 72;
  static const double compactWidth = 48;
  static const double compactBreakpoint = 600;
  static const double desktopBreakpoint = 1024;

  /// §374: the original (overlay drawer) menu width.
  static const double fullWidth = 304;

  static bool isCompact(double screenWidth) => screenWidth < compactBreakpoint;

  /// §398: form factor follows the SHORT side, not the
  /// width. A phone in landscape is ~800 wide but ~360 tall:
  /// width alone gave it the tablet rail (72, icons 24, rows
  /// 56) and the collapsed menu ate the Music screen (Okami
  /// capture, 2026-12-14). Shortest side < 600 stays phone.
  static bool isCompactSize(Size size) => size.shortestSide < compactBreakpoint;

  static double widthForSize(Size size) => isCompactSize(size)
      ? compactWidth
      : size.width < desktopBreakpoint
      ? tabletWidth
      : width;

  static double iconSizeForSize(Size size) => isCompactSize(size)
      ? 20
      : size.width < desktopBreakpoint
      ? 24
      : 26;

  static double expandedIconSizeForSize(Size size) => isCompactSize(size)
      ? 24
      : size.width < desktopBreakpoint
      ? 26
      : 28;

  /// §398: menu row height shrinks on short screens
  /// (landscape phones) so more destinations fit beside
  /// the hamburger instead of scrolling after five icons.
  static double rowHeightForSize(Size size) => size.height < 500 ? 44 : 56;

  static double widthForWidth(double screenWidth) => isCompact(screenWidth)
      ? compactWidth
      : screenWidth < desktopBreakpoint
      ? tabletWidth
      : width;

  static double iconSizeForWidth(double screenWidth) => isCompact(screenWidth)
      ? 20
      : screenWidth < desktopBreakpoint
      ? 24
      : 26;

  /// §374: expanded-form icon size per form factor, so the
  /// glyphs grow with the menu instead of jumping.
  static double expandedIconSizeForWidth(double screenWidth) =>
      isCompact(screenWidth)
      ? 24
      : screenWidth < desktopBreakpoint
      ? 26
      : 28;

  /// §373/§374: unrolled width = original menu width (or
  /// the theme's drawer width), capped only on very small
  /// screens so content stays visible beside it.
  static double fullWidthForWidth(
    double screenWidth, {
    double originalWidth = fullWidth,
  }) {
    final double cap = screenWidth * 0.85;
    return cap < originalWidth
        ? (cap < widthForWidth(screenWidth) ? widthForWidth(screenWidth) : cap)
        : originalWidth;
  }

  /// §398: unrolled width by size — a landscape phone caps
  /// the menu at half the screen so content stays usable
  /// beside it; portrait/tablet/desktop keep §374.
  static double fullWidthForSize(
    Size size, {
    double originalWidth = fullWidth,
  }) {
    final double base = fullWidthForWidth(
      size.width,
      originalWidth: originalWidth,
    );
    if (!isCompactSize(size) || size.width <= size.height) return base;
    final double cap = size.width * 0.5;
    return base > cap ? cap : base;
  }

  @override
  Widget build(BuildContext context) {
    final RouterDrawerController controller = context
        .watch<RouterDrawerController>();
    final ThemeData theme = Theme.of(context);
    // §402: rail glyphs are white; only the current
    // section takes the accent.
    final Color accent = theme.colorScheme.primary;
    final Size screenSize = MediaQuery.sizeOf(context);
    final double railWidth = widthForSize(screenSize);
    final double iconSize = iconSizeForSize(screenSize);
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
          color: accent,
          constraints: tapTarget,
          padding: EdgeInsets.zero,
          // §373: unroll the same menu inline.
          onPressed: () => drawerExpandedSwitch.value = true,
        ),
      ),
      Divider(color: theme.dividerColor),
    ];
    String? currentGroup;
    bool first = true;
    for (final NamedRouterDrawerDestination destination
        in controller.destinations.whereType<NamedRouterDrawerDestination>()) {
      if (!(destination.visible?.call(context) ?? true)) continue;
      final String? group = destination.groupFor(context);
      if (!first && group != currentGroup) {
        children.add(Divider(color: theme.dividerColor));
      }
      first = false;
      currentGroup = group;
      final bool selected = destination.path == controller.drawerSelection;
      final bool enabled = destination.enabled?.call(context) ?? true;
      children.add(
        Tooltip(
          message: context.tr(destination.name),
          child: IconButton(
            icon: IconTheme(
              data: IconTheme.of(context).copyWith(
                size: iconSize,
                color: selected ? accent : Colors.white,
              ),
              child: SizedBox(
                width: iconSize,
                height: iconSize,
                child: FittedBox(
                  child: destination.icon ?? const Icon(Icons.circle_outlined),
                ),
              ),
            ),
            iconSize: iconSize,
            constraints: tapTarget,
            padding: EdgeInsets.zero,
            color: selected ? accent : Colors.white,
            disabledColor: Colors.white.withValues(alpha: 0.38),
            style: IconButton.styleFrom(
              foregroundColor: selected ? accent : Colors.white,
              disabledForegroundColor: Colors.white.withValues(alpha: 0.38),
              backgroundColor: selected
                  ? accent.withValues(alpha: 0.18)
                  : Colors.transparent,
            ),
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
    return MenuNavigatorScope(
      navigatorKey: navigatorKey,
      child: Skeleton.keep(
        child: Material(
          // §371: rail shares the page/drawer background.
          color: theme.scaffoldBackgroundColor,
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
      ),
    );
  }
}

/// The layout sits above the Navigator in MaterialApp's
/// builder, so rail tooltips have no Overlay ancestor yet.
/// The menu gets its own Overlay; its single entry paints
/// the one menu at its current animated size. The entry
/// is created per mount (§418): reusing one entry across
/// mounts (collapsed toggled off/on, split view) threw
/// "OverlayEntry already present in another Overlay".
class _OneMenuOverlay extends StatefulWidget {
  const _OneMenuOverlay({required this.form});

  final Widget form;

  @override
  State<_OneMenuOverlay> createState() => _OneMenuOverlayState();
}

class _OneMenuOverlayState extends State<_OneMenuOverlay> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (context) => widget.form,
  );

  @override
  void didUpdateWidget(_OneMenuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

/// §373/§374: the ONE menu beside the content. Collapsed
/// preference: compact rail width; hamburger animates the
/// same menu growing to the original menu width — width,
/// icon size and text reveal together — while the content
/// (MediaQuery included) adapts to the remaining width;
/// close, choosing a destination, or switching mode
/// shrinks it back to the compact rail (mode switch itself
/// only lives in the expanded form). Expanded preference:
/// no inline menu, normal drawer.
///
/// §392: on desktop, hovering the collapsed menu unrolls
/// it and moving the cursor away rolls it back, with
/// anti-flicker delays both ways. A hamburger click still
/// pins it open until closed by click/destination, so
/// hover never fights the click. Mobile/tablet touch is
/// untouched (no hover region at all).
class RouterDrawerMenuLayout extends StatefulWidget {
  const RouterDrawerMenuLayout({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  /// §392: dwell before hover unrolls the menu, so merely
  /// crossing the rail does not flash it open.
  static const Duration hoverExpandDelay = Duration(milliseconds: 180);

  /// §392: grace after the cursor leaves before a
  /// hover-opened menu rolls back, so brief slips off the
  /// edge do not flicker it shut.
  static const Duration hoverCollapseDelay = Duration(milliseconds: 350);

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<RouterDrawerMenuLayout> createState() => _RouterDrawerMenuLayoutState();
}

class _RouterDrawerMenuLayoutState extends State<RouterDrawerMenuLayout>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: drawerExpandedSwitch.value ? 1 : 0,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  // §392 desktop hover state. [_hoverOpened] marks an
  // expansion hover caused (it rolls back when the cursor
  // leaves); a hamburger click expansion is pinned and
  // hover exit never closes it.
  Timer? _hoverTimer;
  bool _hoveringMenu = false;
  bool _hoverOpened = false;
  bool _settingFromHover = false;

  @override
  void initState() {
    super.initState();
    drawerExpandedSwitch.addListener(_sync);
    drawerCollapsedSwitch.addListener(_sync);
  }

  void _setExpandedFromHover(bool expanded) {
    _settingFromHover = true;
    drawerExpandedSwitch.value = expanded;
    _settingFromHover = false;
  }

  void _onHoverEnter() {
    _hoveringMenu = true;
    _hoverTimer?.cancel();
    // §630: pinned = hover never unrolls, hamburger only.
    if (drawerHoverPinnedSwitch.value) return;
    if (!drawerCollapsedSwitch.value || drawerExpandedSwitch.value) return;
    _hoverTimer = Timer(RouterDrawerMenuLayout.hoverExpandDelay, () {
      if (!mounted || !_hoveringMenu) return;
      if (!drawerCollapsedSwitch.value || drawerExpandedSwitch.value) return;
      _hoverOpened = true;
      _setExpandedFromHover(true);
    });
  }

  void _onHoverExit() {
    _hoveringMenu = false;
    _hoverTimer?.cancel();
    if (!_hoverOpened) return;
    _hoverTimer = Timer(RouterDrawerMenuLayout.hoverCollapseDelay, () {
      // §605: never roll the menu up mid mode-drag.
      if (splitModeDragActive.value) return;
      if (!mounted || _hoveringMenu || !_hoverOpened) return;
      _hoverOpened = false;
      _setExpandedFromHover(false);
    });
  }

  void _sync() {
    if (!_settingFromHover) {
      // Click/destination/mode changes own the expansion:
      // cancel any pending hover action and unpin hover.
      _hoverTimer?.cancel();
      _hoverOpened = false;
    }
    if (!drawerCollapsedSwitch.value) {
      _hoveringMenu = false;
      if (drawerExpandedSwitch.value) drawerExpandedSwitch.value = false;
      _animation.value = 0;
    } else if (drawerExpandedSwitch.value) {
      _animation.forward();
    } else {
      _animation.reverse();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hoverTimer?.cancel();
    drawerExpandedSwitch.removeListener(_sync);
    drawerCollapsedSwitch.removeListener(_sync);
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    // §933 supersedes §453: fullscreen used to hide
    // the rail while its frame/bar auto-hid, and every
    // exit path that missed a release (covered route,
    // hidden workspace tab, split panel, stale hold)
    // stranded the app menu-less — Okami reported it
    // in §799, §880, §910 and again 2026-12-23. The
    // collapsed menu now stays beside the fullscreen
    // stage, in and after fullscreen, whatever the
    // immersive hold does; the hold only hides the
    // playback bar. Content keeps its rail-scaled
    // layout, exactly as outside fullscreen.
    final bool collapsed = drawerCollapsedSwitch.value;
    final double railWidth = RouterDrawerRail.widthForSize(media.size);
    // §455: landscape phones carry the notch/cutout inset
    // on the SIDE. The menu's SafeArea ate the whole 48dp
    // rail (inset >= rail width), so the collapsed menu
    // vanished in landscape and only a sliver of the
    // profile thumbnail showed at the edge (Okami). The
    // rail reserves inset + railWidth; the SafeArea then
    // leaves the full rail visible beside the cutout.
    final double startInset = Directionality.of(context) == TextDirection.ltr
        ? media.viewPadding.left
        : media.viewPadding.right;
    final double effectiveRailWidth = railWidth + startInset;
    // §374: grow to the ORIGINAL menu size (theme drawer
    // width, 304 by default), shrink back to the rail.
    final double fullWidth = RouterDrawerRail.fullWidthForSize(
      media.size,
      originalWidth:
          DrawerTheme.of(context).width ?? RouterDrawerRail.fullWidth,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Panel size (split view primary panel included);
        // form factor still follows the real screen.
        final Size panelSize =
            constraints.hasBoundedWidth && constraints.hasBoundedHeight
            ? constraints.biggest
            : media.size;
        final double panelFullWidth =
            RouterDrawerRail.fullWidthForSize(
              panelSize,
              originalWidth: fullWidth,
            ) +
            startInset;
        return AnimatedBuilder(
          animation: Listenable.merge([
            _curve,
            splitModeDragActive,
            modalMenuCount,
          ]),
          builder: (context, _) {
            final double t = _curve.value;
            final double menuWidth = collapsed
                ? effectiveRailWidth + (panelFullWidth - effectiveRailWidth) * t
                : 0;
            final Widget menuForm = _OneMenu(
              navigatorKey: widget.navigatorKey,
              width: menuWidth,
              fullWidth: panelFullWidth,
              railWidth: railWidth,
              screenSize: media.size,
              expansion: t,
            );
            // §392: hover only exists on desktop; on
            // mobile/tablet the menu keeps click-only behavior.
            final Widget menu = DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: t <= 0
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35 * t),
                          blurRadius: 16 * t,
                          offset: Offset(4 * t, 0),
                        ),
                      ],
              ),
              child: SizedBox(
                width: menuWidth,
                child: ClipRect(child: _OneMenuOverlay(form: menuForm)),
              ),
            );
            // §402: only the rail reserves space beside the
            // content. Unrolling the one menu overlays the
            // content; it never pushes or squashes it, so the
            // content keeps its rail-scaled layout untouched
            // while the menu opens and closes above it.
            // §469: the whole shell (content + playback bar
            // riding over it) gets the Navigator scope: the
            // bar lives above the Navigator, and without the
            // scope tapping its song name navigated from a
            // context with no Navigator and did nothing.
            return MenuNavigatorScope(
              navigatorKey: widget.navigatorKey,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ListenableBuilder(
                      // §971: reserve the bar height under
                      // the CONTENT only; the menu beside
                      // it keeps the full height.
                      listenable: Listenable.merge([
                        PlaybackBarHeightScope.maybeOf(context) ??
                            playbackBarHeight,
                        fullscreenMenuHiddenCount,
                        drawerExpandedSwitch,
                        playbackStageExpanded,
                      ]),
                      builder: (context, _) {
                        final bool barHidden =
                            fullscreenMenuHiddenCount.value > 0 ||
                            drawerExpandedSwitch.value ||
                            // §1057: one blur behind the bar.
                            playbackStageExpanded.value;
                        final double barReserve = barHidden
                            ? 0
                            : (PlaybackBarHeightScope.maybeOf(context) ??
                                      playbackBarHeight)
                                  .value;
                        return Padding(
                          padding: EdgeInsetsDirectional.only(
                            start: collapsed ? effectiveRailWidth : 0,
                            bottom: barReserve,
                          ),
                          // §394: on desktop, dropping a mode icon
                          // dragged out of the menu onto the content
                          // activates split view with that mode.
                          // §987: this subtree (the Navigator)
                          // already sits in the content area
                          // beside the rail, above the bar
                          // reserve; mark it so the expanded
                          // stage does not inset a second time.
                          child: PlaybackContentAreaScope(
                            child: _SplitDropTarget(
                              child: collapsed
                                  // §391: collapsed mode keeps the normal
                                  // content layout, scaled down beside the
                                  // rail; normal mode is untouched.
                                  ? CollapsedContentScale(
                                      screenSize: panelSize,
                                      railWidth: effectiveRailWidth,
                                      menuWidth: effectiveRailWidth,
                                      expansion: 0,
                                      // §971: content ends above
                                      // the bar; menu full height.
                                      contentHeight:
                                          panelSize.height - barReserve,
                                      child: widget.child,
                                    )
                                  : widget.child,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  // §418: tapping outside the unrolled menu
                  // rolls it back to the rail, like tapping
                  // outside a normal drawer closes it.
                  if (collapsed &&
                      t > 0 &&
                      !splitModeDragActive.value &&
                      modalMenuCount.value == 0)
                    PositionedDirectional(
                      start: menuWidth,
                      top: 0,
                      bottom: 0,
                      end: 0,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => drawerExpandedSwitch.value = false,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  if (collapsed)
                    PositionedDirectional(
                      start: 0,
                      top: 0,
                      bottom: 0,
                      width: menuWidth,
                      child: Theme.of(context).isDesktop
                          ? MouseRegion(
                              onEnter: (_) => _onHoverEnter(),
                              onExit: (_) => _onHoverExit(),
                              child: menu,
                            )
                          : menu,
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// §394: drop target over the content for a mode icon
/// dragged out of the menu (desktop, large width only).
/// Dropping activates split view with that mode; dropping
/// the primary mode opens the source picker (same mode,
/// another source). Outside desktop/large width it is a
/// plain pass-through.
class _SplitDropTarget extends StatelessWidget {
  const _SplitDropTarget({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Theme.of(context).isDesktop &&
        MediaQuery.sizeOf(context).width < 1024) {
      return child;
    }
    final Color accent = Theme.of(context).colorScheme.primary;
    return DragTarget<DrawerMode>(
      onAcceptWithDetails: (details) {
        final Settings settings = context.read<Settings>();
        if (details.data == settings.drawerMode.value) {
          showSplitViewPicker(
            context,
            close: () => drawerExpandedSwitch.value = false,
            initialShowSources: true,
          );
        } else {
          settings.splitViewMode.value = details.data;
          settings.splitViewIdentity.value = 0;
          settings.splitViewEnabled.value = true;
          drawerExpandedSwitch.value = false;
        }
      },
      builder: (context, candidate, rejected) => Stack(
        children: [
          child,
          if (candidate.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: accent, width: 3),
                    color: accent.withValues(alpha: 0.08),
                  ),
                  child: Center(
                    child: Chip(
                      avatar: const Icon(Icons.view_column_outlined),
                      label: Text(
                        'Drop to open ${candidate.first!.label} '
                        'in split view',
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// §420: painted scale of collapsed content (1 outside
/// collapsed mode). Height-derived spacing must multiply
/// by this: logical height grows by 1/scale, so a raw
/// `height / 2` minimum painted at full physical height
/// while the image beside the rail painted scaled —
/// the gap under the image grew vs normal (Okami).
class CollapsedContentScaleScope extends InheritedWidget {
  const CollapsedContentScaleScope({
    super.key,
    required this.scale,
    required super.child,
  });

  final double scale;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CollapsedContentScaleScope>()
          ?.scale ??
      1;

  @override
  bool updateShouldNotify(CollapsedContentScaleScope oldWidget) =>
      scale != oldWidget.scale;
}

/// §391: in collapsed-menu mode the content keeps the
/// NORMAL layout (same logical width, breakpoints, grids,
/// segmented buttons, chips and cards) and is only scaled
/// down uniformly to fit beside the rail, so nothing is
/// cut or reflowed just because the rail is present.
/// As the one menu unrolls the scale eases back to 1, so
/// the expanded form keeps normal density. Normal
/// (non-collapsed) mode never passes through here.
class CollapsedContentScale extends StatelessWidget {
  const CollapsedContentScale({
    super.key,
    required this.screenSize,
    required this.railWidth,
    required this.menuWidth,
    required this.expansion,
    required this.child,
    this.contentHeight,
  });

  final Size screenSize;

  /// §971: painted content height when a playback
  /// bar reserves the bottom of the content area;
  /// the logical height follows it instead of the
  /// full screen, so content ends above the bar
  /// while the menu beside it stays full height.
  final double? contentHeight;
  final double railWidth;
  final double menuWidth;

  /// 0 = rail form, 1 = menu fully unrolled.
  final double expansion;
  final Widget child;

  /// Uniform content scale: fit the full normal width
  /// beside the rail, easing to 1 as the menu unrolls.
  double get scale {
    if (screenSize.width <= 0) return 1;
    final double railShare = (railWidth / screenSize.width).clamp(0, 0.25);
    return (1 - railShare * (1 - expansion.clamp(0, 1))).clamp(0.75, 1);
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final double s = scale;
    final double availableWidth = (screenSize.width - menuWidth).clamp(
      0,
      screenSize.width,
    );
    // Logical layout size: at rail form this is the full
    // normal screen size; while unrolling it eases to the
    // remaining width at normal density.
    final double paintedHeight = contentHeight ?? screenSize.height;
    final Size logicalSize = Size(
      s > 0 ? availableWidth / s : availableWidth,
      s > 0 ? paintedHeight / s : paintedHeight,
    );
    EdgeInsets unscale(EdgeInsets insets) => EdgeInsets.fromLTRB(
      insets.left / s,
      insets.top / s,
      insets.right / s,
      insets.bottom / s,
    );
    return ClipRect(
      child: Align(
        alignment: AlignmentDirectional.topStart,
        // §402: the logical box is wider/taller than the
        // space beside the rail; it lays out at full
        // logical size and paints scaled exactly into the
        // space (no black strips, Fiction Home).
        // §424: NOT Transform+OverflowBox — OverflowBox
        // hit-tests against its own (unscaled, smaller)
        // size, so after the transform inverse-mapped the
        // pointer, everything in the end/bottom strip
        // (Search FAB corner included) fell outside that
        // size and taps died. _CollapsedScaleBox owns
        // layout, paint and hit test with one transform.
        child: _CollapsedScaleBox(
          scale: s,
          logicalSize: logicalSize,
          alignment: AlignmentDirectional.topStart.resolve(
            Directionality.of(context),
          ),
          child: MediaQuery(
            data: media.copyWith(
              size: logicalSize,
              padding: unscale(media.padding),
              viewPadding: unscale(media.viewPadding),
              viewInsets: unscale(media.viewInsets),
              systemGestureInsets: unscale(media.systemGestureInsets),
            ),
            child: CollapsedContentScaleScope(scale: s, child: child),
          ),
        ),
      ),
    );
  }
}

/// §424: lays [child] out at [logicalSize], paints it
/// scaled by [scale] into this box, and hit-tests through
/// the same transform, so the whole painted surface —
/// end and bottom edges included — stays tappable.
class _CollapsedScaleBox extends SingleChildRenderObjectWidget {
  const _CollapsedScaleBox({
    required this.scale,
    required this.logicalSize,
    required this.alignment,
    required super.child,
  });

  final double scale;
  final Size logicalSize;
  final Alignment alignment;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCollapsedScaleBox(
        scale: scale,
        logicalSize: logicalSize,
        alignment: alignment,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCollapsedScaleBox renderObject,
  ) {
    renderObject
      ..scale = scale
      ..logicalSize = logicalSize
      ..alignment = alignment;
  }
}

class _RenderCollapsedScaleBox extends RenderProxyBox {
  _RenderCollapsedScaleBox({
    required double scale,
    required Size logicalSize,
    required Alignment alignment,
  }) : _scale = scale,
       _logicalSize = logicalSize,
       _alignment = alignment;

  double _scale;
  double get scale => _scale;
  set scale(double value) {
    if (_scale == value) return;
    _scale = value;
    markNeedsLayout();
  }

  Size _logicalSize;
  Size get logicalSize => _logicalSize;
  set logicalSize(Size value) {
    if (_logicalSize == value) return;
    _logicalSize = value;
    markNeedsLayout();
  }

  Alignment _alignment;
  Alignment get alignment => _alignment;
  set alignment(Alignment value) {
    if (_alignment == value) return;
    _alignment = value;
    markNeedsPaint();
  }

  Size get _paintedSize =>
      Size(_logicalSize.width * _scale, _logicalSize.height * _scale);

  Offset get _childOffset => _alignment.alongSize(
    Size(size.width - _paintedSize.width, size.height - _paintedSize.height),
  );

  Matrix4 get _transform =>
      Matrix4.translationValues(_childOffset.dx, _childOffset.dy, 0)
        ..multiply(Matrix4.diagonal3Values(_scale, _scale, 1));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_paintedSize);

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    child?.layout(BoxConstraints.tight(_logicalSize));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      (context, offset) => context.paintChild(child!, offset),
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (child == null) return false;
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (result, position) => child!.hitTest(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_transform);
  }
}

/// §374: the single menu at any point of its grow/shrink
/// animation. One set of rows: icons slide from rail-center
/// to list-leading while growing, labels fade/slide in,
/// header and Expand tile reveal by height+opacity at
/// full original width (clipped, never reflowed).
/// §605: wraps a mode icon in a desktop drag-to-split
/// Draggable (rail + header share the behavior); plain
/// child elsewhere. Feedback chip, menu stays open and
/// the content drop target stays reachable mid-drag.
Widget _modeDraggable(
  BuildContext context, {
  required DrawerMode mode,
  required Widget child,
}) {
  if (!Theme.of(context).isDesktop || MediaQuery.sizeOf(context).width < 1024) {
    return child;
  }
  final Color accent = Theme.of(context).colorScheme.primary;
  return LongPressDraggable<DrawerMode>(
    // §1131: click first, drag after a beat (see
    // clickDragDelay) — a stranded drag session must
    // never eat the mode/tab clicks after it.
    delay: clickDragDelay,
    data: mode,
    feedback: Material(
      color: Colors.transparent,
      child: Chip(
        avatar: Icon(mode.icon, color: accent),
        label: Text(mode.label),
      ),
    ),
    childWhenDragging: Opacity(opacity: 0.35, child: child),
    onDragStarted: () => splitModeDragActive.value = true,
    onDragEnd: (details) {
      splitModeDragActive.value = false;
      if (details.wasAccepted) return;
      // Fallback: dropped on content but the target was
      // behind the menu overlay — outside menu width
      // still opens split with that mode.
      final Settings? settings = Provider.of<Settings?>(context, listen: false);
      if (settings == null) return;
      final double menuWidth = DrawerTheme.of(context).width ?? 304;
      final bool rtl = Directionality.of(context) == TextDirection.rtl;
      final double screenWidth = MediaQuery.sizeOf(context).width;
      final bool outside = rtl
          ? details.offset.dx < screenWidth - menuWidth
          : details.offset.dx > menuWidth;
      if (!outside) return;
      if (mode == settings.drawerMode.value) {
        showSplitViewPicker(
          context,
          close: () => drawerExpandedSwitch.value = false,
          initialShowSources: true,
        );
      } else {
        settings.splitViewMode.value = mode;
        settings.splitViewIdentity.value = 0;
        settings.splitViewEnabled.value = true;
        drawerExpandedSwitch.value = false;
      }
    },
    child: child,
  );
}

class _OneMenu extends StatelessWidget {
  const _OneMenu({
    required this.navigatorKey,
    required this.width,
    required this.fullWidth,
    required this.railWidth,
    required this.screenSize,
    required this.expansion,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final double width;
  final double fullWidth;
  final double railWidth;
  final Size screenSize;
  final double expansion;

  Widget _reveal(Widget child) {
    if (expansion <= 0) return const SizedBox.shrink();
    return ClipRect(
      child: SizedBox(
        width: width,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          heightFactor: expansion,
          child: Opacity(
            opacity: expansion,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: SizedBox(width: fullWidth, child: child),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final RouterDrawerController controller = context
        .watch<RouterDrawerController>();
    final ThemeData theme = Theme.of(context);
    final double t = expansion;
    final bool expanded = t > 0.5;
    final Color accent = theme.colorScheme.primary;
    final double iconSize = _lerp(
      RouterDrawerRail.iconSizeForSize(screenSize),
      RouterDrawerRail.expandedIconSizeForSize(screenSize),
      t,
    );
    final double leadingWidth = _lerp(railWidth, 56, t);
    // §402: rail icons are white; only the current
    // section/mode takes the accent. Unrolled, icons return
    // to the theme color (selected still accent).
    final Color iconColor =
        Color.lerp(Colors.white, theme.iconTheme.color ?? accent, t) ??
        Colors.white;

    void navigate(NamedRouterDrawerDestination destination) {
      if (expanded) drawerExpandedSwitch.value = false;
      final NavigatorState? navigator = navigatorKey.currentState;
      if (navigator == null) return;
      if (destination.unique) {
        resetNavigatorTo(navigator, destination.path);
      } else {
        navigator.pushNamed(destination.path);
      }
    }

    final double rowHeight = RouterDrawerRail.rowHeightForSize(screenSize);
    final List<Widget> children = [
      SizedBox(
        height: rowHeight,
        child: Row(
          children: [
            SizedBox(
              width: leadingWidth,
              child: Center(
                child: IconButton(
                  icon: Icon(expanded ? Icons.menu_open : Icons.menu),
                  iconSize: iconSize,
                  color: iconColor,
                  tooltip: expanded ? 'Close menu' : 'Open menu',
                  onPressed: () => drawerExpandedSwitch.value = !expanded,
                ),
              ),
            ),
            // §630: desktop pin beside the hamburger.
            // Pinned: hover never unrolls, hamburger only
            // (like Android). Unpinned: hover as before.
            // §653: pin only once the unrolled menu has
            // room beside the hamburger; in the rail it
            // overflowed the header row (split shell).
            if (theme.isDesktop && width >= leadingWidth + 48)
              ValueListenableBuilder<bool>(
                valueListenable: drawerHoverPinnedSwitch,
                builder: (context, pinned, _) => IconButton(
                  key: const ValueKey('drawer-hover-pin'),
                  icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
                  iconSize: iconSize,
                  color: pinned ? accent : iconColor,
                  tooltip: pinned
                      ? 'Menu pinned: hover will not open it (tap to unpin)'
                      : 'Pin menu: open only with the hamburger',
                  onPressed: () => setDrawerHoverPinned?.call(!pinned),
                ),
              ),
          ],
        ),
      ),
    ];
    // §402: profile photo at the top of the rail, under
    // the hamburger; folds away as the header unrolls.
    if (controller.drawerRailAvatar != null && t < 1) {
      children.add(
        ClipRect(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            heightFactor: 1 - t,
            child: Opacity(
              opacity: 1 - t,
              child: SizedBox(
                width: leadingWidth,
                child: Center(child: controller.drawerRailAvatar!(context)),
              ),
            ),
          ),
        ),
      );
    }
    // §402: mode icons vertical in the rail, under the
    // hamburger, so modes switch without unrolling first.
    // They fold away as the menu unrolls (the header's
    // horizontal switcher takes over there).
    final Settings? settings = Provider.of<Settings?>(context, listen: false);
    if (settings != null && t < 1) {
      final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
      children.add(
        ClipRect(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            heightFactor: 1 - t,
            child: Opacity(
              opacity: 1 - t,
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  settings.drawerMode,
                  settings.splitViewMode,
                  settings.disabledDrawerModes,
                  settings.drawerModeOrder,
                ]),
                builder: (context, _) {
                  final DrawerMode current =
                      scope?.mode ?? settings.drawerMode.value;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final DrawerMode mode in drawerModeSwitcherEntries(
                        settings.enabledDrawerModes,
                      ))
                        SizedBox(
                          width: leadingWidth,
                          height: rowHeight,
                          child: Center(
                            child: Tooltip(
                              message: mode.isGalleryVariant
                                  ? 'Gallery / Manga / Series'
                                  : mode.isMultimediaVariant
                                  ? 'Multimedia / Streaming'
                                  : context.tr(mode.label),
                              // §605: rail mode icons are
                              // draggable out to split view
                              // on desktop, like the header
                              // switcher; click still switches.
                              child: _modeDraggable(
                                context,
                                mode: mode,
                                child: Builder(
                                  builder: (context) {
                                    // §958: rail tap activates via
                                    // pointer AND IconButton, guarded.
                                    final ClickActivationGuard modeGuard =
                                        ClickActivationGuard();
                                    Future<void> activateMode() async {
                                      if (!modeGuard.tryRun()) return;
                                      // §713: same as the expanded
                                      // switcher — roll the menu
                                      // before the variant sheet
                                      // (a mid-animation/hover
                                      // unroll covered it) and
                                      // apply the pick from
                                      // captured refs, never from
                                      // a possibly unmounted
                                      // context.
                                      DrawerMode chosen = mode;
                                      if ((mode.isMultimediaVariant ||
                                              mode.isGalleryVariant) &&
                                          drawerVariantChoices(
                                                mode,
                                                settings.enabledDrawerModes,
                                              ).length >
                                              1) {
                                        final NavigatorState? sheetNavigator =
                                            MenuNavigatorScope.maybeOf(
                                              context,
                                            ) ??
                                            Navigator.maybeOf(
                                              context,
                                              rootNavigator: true,
                                            );
                                        final BuildContext sheetHost =
                                            sheetNavigator?.overlay?.context ??
                                            context;
                                        drawerExpandedSwitch.value = false;
                                        final DrawerMode? picked =
                                            await showDrawerVariantChooser(
                                              sheetHost,
                                              settings.enabledDrawerModes,
                                              current:
                                                  mode.sharesModeButtonWith(
                                                    current,
                                                  )
                                                  ? current
                                                  : mode,
                                            );
                                        if (picked == null) {
                                          return;
                                        }
                                        chosen = picked;
                                      }
                                      if (scope != null) {
                                        scope.onModeChanged(chosen);
                                      } else {
                                        settings.drawerMode.value = chosen;
                                      }
                                      controller.refresh();
                                      final NavigatorState? navigator =
                                          navigatorKey.currentState;
                                      if (navigator != null &&
                                          controller.destinations.any(
                                            (d) => d.path == '/',
                                          )) {
                                        resetNavigatorTo(navigator, '/');
                                      }
                                    }

                                    return PointerClickActivator(
                                      onActivate: activateMode,
                                      child: IconButton(
                                        icon: Icon(
                                          (mode == current ||
                                                  mode.sharesModeButtonWith(
                                                    current,
                                                  ))
                                              ? ((mode.isMultimediaVariant ||
                                                        mode.isGalleryVariant)
                                                    ? current.icon
                                                    : mode.icon)
                                              : mode.outlinedIcon,
                                        ),
                                        iconSize: iconSize,
                                        color:
                                            (mode == current ||
                                                mode.sharesModeButtonWith(
                                                  current,
                                                ))
                                            ? accent
                                            : Colors.white,
                                        style: IconButton.styleFrom(
                                          backgroundColor:
                                              (mode == current ||
                                                  mode.sharesModeButtonWith(
                                                    current,
                                                  ))
                                              ? accent.withValues(alpha: 0.18)
                                              : Colors.transparent,
                                        ),
                                        onPressed: activateMode,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      Divider(color: theme.dividerColor),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    }
    if (controller.drawerHeader != null) {
      children.add(_reveal(controller.drawerHeader!(context)));
    }
    children.add(
      _reveal(
        ValueListenableBuilder<bool>(
          valueListenable: drawerCollapsedSwitch,
          builder: (context, collapsed, _) => _collapseSplitRow(
            context,
            collapsed: collapsed,
            iconSize: iconSize,
            close: () => drawerExpandedSwitch.value = false,
            onCollapseTap: () {
              drawerExpandedSwitch.value = false;
              setDrawerCollapsed?.call(!collapsed);
            },
          ),
        ),
      ),
    );
    children.add(Divider(color: theme.dividerColor));
    String? currentGroup;
    bool first = true;
    for (final NamedRouterDrawerDestination destination
        in controller.destinations.whereType<NamedRouterDrawerDestination>()) {
      if (!(destination.visible?.call(context) ?? true)) continue;
      final String? group = destination.groupFor(context);
      if (!first && group != currentGroup) {
        children.add(Divider(color: theme.dividerColor));
      }
      first = false;
      currentGroup = group;
      final bool selected = destination.path == controller.drawerSelection;
      final bool enabled = destination.enabled?.call(context) ?? true;
      final Widget row = Material(
        color: selected ? accent.withValues(alpha: 0.18) : Colors.transparent,
        child: InkWell(
          onTap: enabled ? () => navigate(destination) : null,
          child: SizedBox(
            height: rowHeight,
            child: Row(
              children: [
                SizedBox(
                  width: leadingWidth,
                  child: Center(
                    child: IconTheme(
                      data: IconTheme.of(context).copyWith(
                        size: iconSize,
                        color: enabled
                            ? (selected ? accent : iconColor)
                            : iconColor.withValues(alpha: 0.38),
                      ),
                      child: SizedBox(
                        width: iconSize,
                        height: iconSize,
                        child: FittedBox(
                          child:
                              destination.icon ??
                              const Icon(Icons.circle_outlined),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: t <= 0.02
                      ? const SizedBox.shrink()
                      : Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset((1 - t) * -8, 0),
                            child: Text(
                              context.tr(destination.name),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: selected
                                    ? accent
                                    : theme.textTheme.titleMedium?.color,
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      );
      children.add(
        expanded
            ? row
            : Tooltip(message: context.tr(destination.name), child: row),
      );
    }
    return MenuNavigatorScope(
      navigatorKey: navigatorKey,
      child: Skeleton.keep(
        child: Material(
          // §371: menu shares the page/drawer background.
          color: theme.scaffoldBackgroundColor,
          child: SizedBox(
            width: width,
            child: SafeArea(
              child: PrimaryScrollController(
                controller: ScrollController(),
                child: ListView(
                  padding: EdgeInsets.symmetric(vertical: _lerp(8, 0, t)),
                  children: children,
                ),
              ),
            ),
          ),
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
  // §393: the shared drawer selection belongs to the
  // primary panel; secondary routes must not steal it.
  final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
  if ((scope?.isSecondaryPanel ?? false) && !(scope?.hasInlineMenu ?? false)) {
    return;
  }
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

/// §650: also remembers the named-route stack of its
/// Navigator (primary, split secondary, each tab), so a
/// source switch knows the section currently open in
/// that panel and can keep it — or fall back to Home
/// only when the new source has no such section.
class AnyRouteObserver extends RouteObserver<Route<Object?>> {
  final List<String> routes = [];

  void _push(Route<dynamic>? route) {
    final String? name = route?.settings.name;
    if (name != null) routes.add(name);
  }

  void _remove(Route<dynamic>? route) {
    final String? name = route?.settings.name;
    if (name == null) return;
    final int index = routes.lastIndexOf(name);
    if (index >= 0) routes.removeAt(index);
  }

  /// The topmost named route that is a drawer section,
  /// or null when only unnamed pages are open.
  String? currentSection(Set<String> sectionPaths) {
    for (final String route in routes.reversed) {
      if (sectionPaths.contains(route)) return route;
    }
    return null;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _push(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _remove(route);
    super.didPop(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _remove(route);
    super.didRemove(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _remove(oldRoute);
    _push(newRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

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
