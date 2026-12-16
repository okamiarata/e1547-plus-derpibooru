import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/widget/avatar.dart';
import 'package:e1547/user/widget/loading.dart';
import 'package:flutter/material.dart';

class UserDrawerHeader extends StatelessWidget {
  const UserDrawerHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<Client>(
      builder: (context, client, child) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DrawerHeader(
            child: Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: context.read<Settings>().noSourceSelected,
                builder: (context, noSource, _) => noSource
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircleAvatar(
                            radius: 32,
                            child: Icon(Icons.person, size: 32),
                          ),
                          const SizedBox(height: 8),
                          Text(context.tr('Anonymous')),
                          TextButton.icon(
                            onPressed: () => showAddSourceSheet(context),
                            icon: const Icon(Icons.add),
                            label: Text(context.tr('Add account / source')),
                          ),
                        ],
                      )
                    : const CurrentIdentityTile(),
              ),
            ),
          ),
          const GlobalContentSwitches(showAi: false),
          const DrawerModeSwitcher(),
          const PhilomenaWebSessionWarning(),
          const FurAffinityWebSessionWarning(),
          const TwitterNitterInstanceWarning(),
          const BlueskySessionWarning(),
          const PixivSessionWarning(),
          const RedditAvailabilityWarning(),
        ],
      ),
    );
  }
}

/// §402: profile photo in the collapsed rail, under the
/// hamburger. §418: tap opens the profile (Accounts when
/// guest/no username). The rail lives above the Navigator,
/// so navigation goes through [MenuNavigatorScope] —
/// Navigator.of here threw and the tap did nothing.
class UserRailAvatar extends StatelessWidget {
  const UserRailAvatar({super.key});

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    // §465: rail photo follows the Multimedia source
    // account while its page is open.
    return ValueListenableBuilder<Identity?>(
      valueListenable: multimediaCurrentIdentity,
      builder: (context, multimedia, _) {
        final Identity identity = multimedia ?? active;
        return Tooltip(
          message: identity.usernameOrAnon,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => MenuNavigatorScope.maybeOf(context)?.push(
              MaterialPageRoute(
                builder: (context) => identity.username != null
                    ? UserLoadingPage.name(identity.username!)
                    : const IdentitiesPage(),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: IdentityAvatar(identity, radius: 16),
            ),
          ),
        );
      },
    );
  }
}

/// The drawer modes (viewer / creator / characters / feeds) as
/// icons under the profile image. Tapping one switches the
/// drawer menu to that mode; the active mode shows its filled icon
/// in the theme's primary color on a tint of that same color, so
/// the mode is readable at a glance in every theme — the glyph
/// itself changes color, it is not just filled in. Inactive modes
/// use the outlined variant with `onSurfaceVariant` foreground.
/// The mode is stored in settings, so it survives restarts. Modes
/// never change the active source.
///
/// Task 13: only the modes enabled in Settings are shown, in the
/// user's saved order. Settings guarantees the current mode is
/// always enabled (disabling it falls back to the first enabled
/// mode), so the name above the icons always matches an icon.
///
/// Task 8: tapping a mode goes to that mode's Home. From
/// another page the Home is pushed on top, so the back arrow
/// returns to where the user was; from a Home it replaces it,
/// so Homes never stack. Navigation only happens when the
/// router destinations are known (they always are in the app);
/// an isolated switcher just switches the mode.
class DrawerModeSwitcher extends StatelessWidget {
  const DrawerModeSwitcher({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Settings settings = context.read<Settings>();
    return ListenableBuilder(
      listenable: Listenable.merge([
        settings.drawerMode,
        settings.splitViewMode,
        settings.disabledDrawerModes,
        settings.drawerModeOrder,
      ]),
      builder: (context, child) {
        // §393: inside a split panel the switcher shows and
        // changes that panel's mode only.
        final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
        final DrawerMode mode = scope?.mode ?? settings.drawerMode.value;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Task 5: current mode name above the icons, accent.
              Text(
                context.tr(mode.label),
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: settings.enabledDrawerModes.map((value) {
                  final bool active = value == mode;
                  final Widget button = IconButton(
                    tooltip: value.label,
                    // The color is set on the icon itself AND via the
                    // button style: the style is what the tests check,
                    // the icon color is what always renders, so the
                    // active mode is visibly colored in every theme.
                    icon: Icon(
                      active ? value.icon : value.outlinedIcon,
                      color: active
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    onPressed: () {
                      // §418: in the unrolled menu there is
                      // no Navigator ancestor; use the menu's.
                      final NavigatorState? navigator =
                          MenuNavigatorScope.maybeOf(context);
                      if (navigator == null) return;
                      final String? currentPath = ModalRoute.of(
                        context,
                      )?.settings.name;
                      final RouterDrawerController controller = context
                          .read<RouterDrawerController>();
                      if (scope != null) {
                        scope.onModeChanged(value);
                      } else {
                        context.read<Settings>().drawerMode.value = value;
                      }
                      controller.refresh();
                      drawerExpandedSwitch.value = false;
                      Scaffold.maybeOf(context)?.closeDrawer();
                      if (!controller.destinations.any(
                        (destination) => destination.path == '/',
                      )) {
                        return;
                      }
                      // Task 8: the tapped mode's Home, with
                      // back returning to where the user was
                      // (pushed), and no stacked Homes when
                      // already on one (replaced).
                      if (drawerCollapsedSwitch.value &&
                          MenuNavigatorScope.maybeOf(context) != null) {
                        // §420: mode buttons in the open
                        // collapsed menu work exactly like
                        // the rail's: switch + Home reset,
                        // menu back to rail (already closed
                        // above), never a stacked Home.
                        resetNavigatorTo(navigator, '/');
                      } else if (currentPath == '/') {
                        navigator.pushReplacementNamed('/');
                      } else {
                        navigator.pushNamed('/');
                      }
                    },
                    style: active
                        ? IconButton.styleFrom(
                            backgroundColor: colorScheme.primary.withValues(
                              alpha: 0.16,
                            ),
                            foregroundColor: colorScheme.primary,
                          )
                        : IconButton.styleFrom(
                            foregroundColor: colorScheme.onSurfaceVariant,
                          ),
                  );
                  // §394: on desktop, drag a mode icon out
                  // of the menu onto the content to activate
                  // split view with that mode (the same mode
                  // opens the source picker). Click still
                  // switches mode as before.
                  final bool canDrag =
                      Theme.of(context).isDesktop &&
                      MediaQuery.sizeOf(context).width >= 1024;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: canDrag
                        ? Draggable<DrawerMode>(
                            data: value,
                            feedback: Material(
                              color: Colors.transparent,
                              child: Chip(
                                avatar: Icon(
                                  value.icon,
                                  color: colorScheme.primary,
                                ),
                                label: Text(value.label),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.35,
                              child: button,
                            ),
                            onDragEnd: (details) {
                              // Fallback for the overlay drawer,
                              // where the content drop target
                              // sits behind the barrier: ending
                              // the drag outside the menu width
                              // still activates split view.
                              if (details.wasAccepted) return;
                              final double screenWidth = MediaQuery.sizeOf(
                                context,
                              ).width;
                              final double menuWidth =
                                  DrawerTheme.of(context).width ?? 304;
                              final bool rtl =
                                  Directionality.of(context) ==
                                  TextDirection.rtl;
                              final bool outside = rtl
                                  ? details.offset.dx < screenWidth - menuWidth
                                  : details.offset.dx > menuWidth;
                              if (!outside) return;
                              if (value == settings.drawerMode.value) {
                                showSplitViewPicker(
                                  context,
                                  close: () =>
                                      Scaffold.maybeOf(context)?.closeDrawer(),
                                  initialShowSources: true,
                                );
                              } else {
                                settings.splitViewMode.value = value;
                                settings.splitViewIdentity.value = 0;
                                settings.splitViewEnabled.value = true;
                                drawerExpandedSwitch.value = false;
                                Scaffold.maybeOf(context)?.closeDrawer();
                              }
                            },
                            child: button,
                          )
                        : button,
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }
}
