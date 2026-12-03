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
      builder: (context, client, child) => const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DrawerHeader(child: Center(child: CurrentIdentityTile())),
          DrawerModeSwitcher(),
          PhilomenaWebSessionWarning(),
          FurAffinityWebSessionWarning(),
        ],
      ),
    );
  }
}

/// The three drawer modes (viewer / creator / characters) as icons
/// under the profile image. Tapping one switches the drawer menu to
/// that mode; the active mode is highlighted. The mode is stored in
/// settings, so it survives restarts. Modes only change the drawer
/// menu — never the active source.
class DrawerModeSwitcher extends StatelessWidget {
  const DrawerModeSwitcher({super.key});

  // The active mode must be unmistakable in every theme: a filled
  // icon on a full `primary` background with `onPrimary`
  // foreground. Inactive modes use the outlined variant with
  // `onSurfaceVariant` foreground — the old `primaryContainer` /
  // `onPrimaryContainer` pair read as unmarked in some themes.
  static const Map<DrawerMode, IconData> _activeIcons = {
    DrawerMode.viewer: Icons.image,
    DrawerMode.creator: Icons.brush,
    DrawerMode.characters: Icons.pets,
  };

  static const Map<DrawerMode, IconData> _inactiveIcons = {
    DrawerMode.viewer: Icons.image_outlined,
    DrawerMode.creator: Icons.brush_outlined,
    DrawerMode.characters: Icons.pets_outlined,
  };

  static const Map<DrawerMode, String> _labels = {
    DrawerMode.viewer: 'Viewer',
    DrawerMode.creator: 'Creator',
    DrawerMode.characters: 'Characters',
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DrawerMode>(
      valueListenable: context.read<Settings>().drawerMode,
      builder: (context, mode, child) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: DrawerMode.values.map((value) {
            final bool active = value == mode;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: IconButton(
                tooltip: _labels[value],
                icon: Icon(
                  active ? _activeIcons[value] : _inactiveIcons[value],
                ),
                onPressed: () {
                  context.read<Settings>().drawerMode.value = value;
                  context.read<RouterDrawerController>().refresh();
                },
                style: active
                    ? IconButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onPrimary,
                      )
                    : IconButton.styleFrom(
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}
