import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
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
                          const Text('Anonymous'),
                          TextButton.icon(
                            onPressed: () => showAddSourceSheet(context),
                            icon: const Icon(Icons.add),
                            label: const Text('Add account / source'),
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
        settings.disabledDrawerModes,
        settings.drawerModeOrder,
      ]),
      builder: (context, child) {
        final DrawerMode mode = settings.drawerMode.value;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Task 5: current mode name above the icons, accent.
              Text(
                mode.label,
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: settings.enabledDrawerModes.map((value) {
                  final bool active = value == mode;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: IconButton(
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
                        final NavigatorState navigator = Navigator.of(context);
                        final String? currentPath = ModalRoute.of(
                          context,
                        )?.settings.name;
                        final RouterDrawerController controller = context
                            .read<RouterDrawerController>();
                        context.read<Settings>().drawerMode.value = value;
                        controller.refresh();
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
                        if (currentPath == '/') {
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
                    ),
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
