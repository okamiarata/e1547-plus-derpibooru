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
    // §627: rail photo = this panel's account.
    final Identity identity = context.watch<IdentityClient>().identity;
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
                children: drawerModeSwitcherEntries(settings.enabledDrawerModes)
                    .map((value) {
                      // §707: one button for Multimedia and
                      // Streaming; it shows the active variant
                      // and asks which variant on tap.
                      final bool variantGroup =
                          (value.isMultimediaVariant || value.isGalleryVariant);
                      final bool active =
                          value == mode || value.sharesModeButtonWith(mode);
                      final DrawerMode shown = active && variantGroup
                          ? mode
                          : value;
                      // §958: Android tap must switch mode
                      // even if the pointer activator drops
                      // it — the IconButton's own onPressed
                      // runs the same activation, guarded so
                      // one tap never runs it twice.
                      final ClickActivationGuard modeGuard =
                          ClickActivationGuard();
                      Future<void> activateMode() async {
                        if (!modeGuard.tryRun()) return;
                        // §713 (Okami 2026-12-19): capture
                        // everything BEFORE the chooser.
                        // The unrolled shell menu sits ABOVE
                        // the Navigator, so it covered the
                        // variant sheet and ate its taps
                        // (the collapsed rail, t=0, worked).
                        // Rolling the menu first — the §605
                        // split-picker pattern — uncovers
                        // the sheet, but it also unmounts
                        // this header, so applying the pick
                        // must not depend on this context
                        // still being mounted.
                        final bool hadMenuNavigator =
                            MenuNavigatorScope.maybeOf(context) != null;
                        final NavigatorState? navigator =
                            MenuNavigatorScope.maybeOf(context) ??
                            Navigator.maybeOf(context, rootNavigator: true);
                        final String? currentPath = ModalRoute.of(
                          context,
                        )?.settings.name;
                        final RouterDrawerController controller = context
                            .read<RouterDrawerController>();
                        final ScaffoldState? scaffold = Scaffold.maybeOf(
                          context,
                        );
                        DrawerMode chosen = value;
                        if (variantGroup &&
                            drawerVariantChoices(
                                  value,
                                  settings.enabledDrawerModes,
                                ).length >
                                1) {
                          final BuildContext sheetHost =
                              navigator?.overlay?.context ?? context;
                          drawerExpandedSwitch.value = false;
                          scaffold?.closeDrawer();
                          final DrawerMode? picked =
                              await showDrawerVariantChooser(
                                sheetHost,
                                settings.enabledDrawerModes,
                                current: active ? mode : value,
                              );
                          if (picked == null) return;
                          chosen = picked;
                        }
                        if (scope != null) {
                          scope.onModeChanged(chosen);
                        } else {
                          settings.drawerMode.value = chosen;
                        }
                        controller.refresh();
                        drawerExpandedSwitch.value = false;
                        scaffold?.closeDrawer();
                        if (navigator == null ||
                            !controller.destinations.any(
                              (destination) => destination.path == '/',
                            )) {
                          return;
                        }
                        // Task 8: the tapped mode's Home, with
                        // back returning to where the user was
                        // (pushed), and no stacked Homes when
                        // already on one (replaced).
                        if (drawerCollapsedSwitch.value && hadMenuNavigator) {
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
                      }

                      final Widget button = PointerClickActivator(
                        // §949: click activates even when the
                        // mode drag wins the gesture arena.
                        onActivate: activateMode,
                        child: IconButton(
                          tooltip: value.isGalleryVariant
                              ? 'Gallery / Manga / Series'
                              : value.isMultimediaVariant
                              ? 'Multimedia / Streaming'
                              : value.label,
                          // The color is set on the icon itself AND via the
                          // button style: the style is what the tests check,
                          // the icon color is what always renders, so the
                          // active mode is visibly colored in every theme.
                          icon: Icon(
                            active ? shown.icon : shown.outlinedIcon,
                            color: active
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                          onPressed: activateMode,
                          style: active
                              ? IconButton.styleFrom(
                                  backgroundColor: colorScheme.primary
                                      .withValues(alpha: 0.16),
                                  foregroundColor: colorScheme.primary,
                                )
                              : IconButton.styleFrom(
                                  foregroundColor: colorScheme.onSurfaceVariant,
                                ),
                        ),
                      );
                      // §394: on desktop, drag a mode icon out
                      // of the menu onto the content to activate
                      // split view with that mode (the same mode
                      // opens the source picker). Click still
                      // switches mode as before.
                      // §1081: tablet/PC only, like the
                      // rest of the tabs/windows system.
                      final bool canDrag =
                          Theme.of(context).isDesktop ||
                          tabsWindowsEnabledForContext(context);
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: canDrag
                            ? LongPressDraggable<DrawerMode>(
                                // §1131: click first, drag
                                // after a beat (clickDragDelay).
                                delay: clickDragDelay,
                                data: value,
                                // §605: keep menu open + drop
                                // target reachable during drag.
                                onDragStarted: () =>
                                    splitModeDragActive.value = true,
                                feedback: Material(
                                  color: Colors.transparent,
                                  child: Chip(
                                    avatar: Icon(
                                      shown.icon,
                                      color: colorScheme.primary,
                                    ),
                                    label: Text(shown.label),
                                  ),
                                ),
                                childWhenDragging: Opacity(
                                  opacity: 0.35,
                                  child: button,
                                ),
                                onDragEnd: (details) {
                                  splitModeDragActive.value = false;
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
                                      ? details.offset.dx <
                                            screenWidth - menuWidth
                                      : details.offset.dx > menuWidth;
                                  if (!outside) return;
                                  if (value == settings.drawerMode.value) {
                                    showSplitViewPicker(
                                      context,
                                      close: () => Scaffold.maybeOf(
                                        context,
                                      )?.closeDrawer(),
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
                    })
                    .toList(),
              ),
            ],
          ),
        );
      },
    );
  }
}
