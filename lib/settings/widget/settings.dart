import 'dart:async';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:local_auth/local_auth.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<Settings>(
      builder: (context, settings, child) => Scaffold(
        appBar: DefaultAppBar(title: Text(context.tr('Settings'))),
        // Sections keep the menu button: the drawer lives on this page.
        drawer: routerDrawerFor(context),
        body: LimitedWidthLayout.builder(
          builder: (context) => ListView(
            primary: true,
            padding: defaultActionListPadding.add(
              LimitedWidthLayout.of(context).padding,
            ),
            children: [
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: context.tr('Account'),
              ),
              Consumer<IdentityClient>(
                builder: (context, client, child) => IdentityTile(
                  identity: client.identity,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const IdentitiesPage(),
                    ),
                  ),
                  trailing: const Icon(Icons.swap_horiz),
                ),
              ),
              const Divider(),
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: context.tr('User'),
              ),
              Consumer<Client>(
                builder: (context, client, child) => ValueListenableBuilder(
                  valueListenable: client.traits,
                  builder: (context, traits, child) => ListTile(
                    title: Text(context.tr('Blacklist')),
                    leading: const Icon(Icons.block),
                    subtitle: traits.denylist.isNotEmpty
                        ? Text(
                            '${traits.denylist.join(' ').split(' ').trim().where((e) => e[0] != '-').length} tags blocked',
                          )
                        : null,
                    onTap: () => Navigator.pushNamed(context, '/blacklist'),
                  ),
                ),
              ),
              Consumer<Client>(
                builder: (context, client, child) => SubStream<int>(
                  create: () => client.follows.count().streamed,
                  keys: [client],
                  builder: (context, snapshot) => ListTile(
                    title: Text(context.tr('Follows')),
                    subtitle: snapshot.data != null && snapshot.data != 0
                        ? Text('${snapshot.data} searches followed')
                        : null,
                    leading: const Icon(Icons.person_add),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const FollowEditor(),
                      ),
                    ),
                  ),
                ),
              ),
              Consumer<Client>(
                builder: (context, client, child) => SubStream<int>(
                  create: () => client.histories.count().streamed,
                  keys: [client],
                  builder: (context, countSnapshot) {
                    int? count = countSnapshot.data;
                    return ValueListenableBuilder(
                      valueListenable: client.traits,
                      builder: (context, traits, child) {
                        bool enabled = traits.writeHistory ?? true;
                        return DividerListTile(
                          title: Text(context.tr('History')),
                          subtitle: enabled && count != null
                              ? Text('$count pages visited')
                              : null,
                          leading: const Icon(Icons.history),
                          onTap: () => Navigator.pushNamed(context, '/history'),
                          onTapSeparated: () => client.traits.value = client
                              .traits
                              .value
                              .copyWith(writeHistory: !enabled),
                          separated: Switch(
                            value: enabled,
                            onChanged: (value) => client.traits.value = client
                                .traits
                                .value
                                .copyWith(writeHistory: value),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              const Divider(),
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: context.tr('Appearance'),
              ),
              ValueListenableBuilder<AppTheme>(
                valueListenable: settings.theme,
                builder: (context, value, child) => ListTile(
                  title: Text(context.tr('Theme')),
                  subtitle: Text(value.label),
                  leading: const Icon(Icons.brightness_6),
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (context) => SimpleDialog(
                        title: Text(context.tr('Theme')),
                        children: [
                          for (final (category, themes)
                              in AppTheme.grouped) ...[
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 24,
                                right: 24,
                                top: 16,
                                bottom: 4,
                              ),
                              child: Text(
                                category.toUpperCase(),
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                            for (final theme in themes)
                              ListTile(
                                title: Text(theme.label),
                                trailing: Container(
                                  height: 28,
                                  width: 28,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: theme.data.cardColor,
                                    border: Border.all(
                                      color: Theme.of(context).iconTheme.color!,
                                    ),
                                  ),
                                ),
                                onTap: () {
                                  settings.theme.value = theme;
                                  settings.selectedCustomTheme.value = '';
                                  Navigator.of(context).maybePop();
                                },
                              ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
              ListTile(
                title: Text(context.tr('Custom theme, app name & icon')),
                subtitle: Text(
                  settings.activeCustomTheme?.name ?? displayAppName.value,
                ),
                leading: const AppIcon(radius: 18),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const AppearanceSettingsPage(),
                  ),
                ),
              ),
              Column(
                children: [
                  ValueListenableBuilder<int>(
                    valueListenable: settings.tileSize,
                    builder: (context, value, child) => ListTile(
                      title: Text(context.tr('Tile size')),
                      subtitle: Text(value.toString()),
                      leading: const Icon(Icons.crop),
                      onTap: () => showDialog(
                        context: context,
                        builder: (context) => RangeDialog(
                          title: Text(context.tr('Tile size')),
                          value: NumberRange(value),
                          initialMode: RangeDialogMode.exact,
                          enforceMax: false,
                          canChangeMode: false,
                          division: (300 / 50).round(),
                          min: 100,
                          max: 400,
                          onSubmit: (value) {
                            if (value == null || value.value <= 0) {
                              return;
                            }
                            settings.tileSize.value = value.value;
                          },
                        ),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<GridQuilt>(
                    valueListenable: settings.quilt,
                    builder: (context, value, child) => GridSettingsTile(
                      state: value,
                      onChange: (value) => settings.quilt.value = value,
                    ),
                  ),
                ],
              ),
              ValueListenableBuilder<bool>(
                valueListenable: settings.showPostInfo,
                builder: (context, value, child) => SwitchListTile(
                  title: Text(context.tr('Post info')),
                  subtitle: Text(
                    value ? 'info on post tiles' : 'image tiles only',
                  ),
                  secondary: const Icon(Icons.subtitles),
                  value: value,
                  onChanged: (value) => settings.showPostInfo.value = value,
                ),
              ),
              ValueListenableBuilder<Handedness>(
                valueListenable: settings.handedness,
                builder: (context, value, child) => HandednessSettingsTile(
                  state: value,
                  onChange: (value) => settings.handedness.value = value,
                ),
              ),
              const Divider(),
              // Task 9: the initial configuration stays
              // changeable here — the same shared controls
              // as the first-launch onboarding step
              // (language, NSFW, AI sources/tags), writing
              // the same Settings values.
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: context.tr('Initial setup'),
              ),
              InitialSetupSettings(settings: settings),
              const Divider(),
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: context.tr('Modes'),
              ),
              DrawerModesSettings(settings: settings),
              // §359: collapse the menu to an icon rail.
              ValueListenableBuilder<bool>(
                valueListenable: settings.drawerCollapsed,
                builder: (context, collapsed, child) => SwitchListTile(
                  title: Text(context.tr('Collapse menu')),
                  subtitle: Text(
                    collapsed
                        ? 'Icon rail without text beside the content'
                        : 'Full drawer with names',
                  ),
                  secondary: const Icon(Icons.view_sidebar_outlined),
                  value: collapsed,
                  onChanged: (value) => settings.drawerCollapsed.value = value,
                ),
              ),
              // §393: split view, two modes at once on
              // desktop / large tablets.
              ListenableBuilder(
                listenable: Listenable.merge([
                  settings.splitViewEnabled,
                  settings.splitViewOrientation,
                  settings.splitViewMode,
                  settings.drawerMode,
                  settings.disabledDrawerModes,
                  settings.drawerModeOrder,
                ]),
                builder: (context, _) {
                  final bool split = settings.splitViewEnabled.value;
                  // §394: same mode on another source needs
                  // only one enabled mode.
                  final bool canSplit = settings.enabledDrawerModes.isNotEmpty;
                  final bool horizontal = settings.splitViewHorizontal;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SwitchListTile(
                        title: Text(context.tr('Split view')),
                        subtitle: Text(
                          context.tr(
                            'Two panels at the same time: another mode, or the same mode on another source (desktop / large tablet)',
                          ),
                        ),
                        secondary: const Icon(Icons.view_column_outlined),
                        value: split && canSplit,
                        onChanged: canSplit
                            ? (value) => settings.splitViewEnabled.value = value
                            : null,
                      ),
                      if (split && canSplit) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment<bool>(
                                value: false,
                                icon: Icon(Icons.view_column_outlined),
                                label: Text('Vertical'),
                              ),
                              ButtonSegment<bool>(
                                value: true,
                                icon: Icon(Icons.view_stream_outlined),
                                label: Text('Horizontal'),
                              ),
                            ],
                            selected: {horizontal},
                            onSelectionChanged: (selection) =>
                                settings.splitViewOrientation.value =
                                    selection.first ? 'horizontal' : 'vertical',
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Wrap(
                            spacing: 8,
                            children: [
                              // §394: every enabled mode, the
                              // current one included (same mode,
                              // another source from the menu
                              // button beside Collapse menu).
                              for (final DrawerMode mode
                                  in settings.enabledDrawerModes)
                                CenteredChoiceChip(
                                  icon: mode.icon,
                                  label: context.tr(mode.label),
                                  selected:
                                      settings.effectiveSplitViewMode == mode,
                                  onSelected: (_) =>
                                      settings.splitViewMode.value = mode,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
              const Divider(),
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: context.tr('Interactions'),
              ),
              if (!Platform.isIOS)
                ValueListenableBuilder<String?>(
                  valueListenable: settings.downloadPath,
                  builder: (context, value, child) => ListTile(
                    title: Text(context.tr('Download location')),
                    subtitle: value != null
                        ? Text(FileDownloader.displayPath(value))
                        : null,
                    leading: const Icon(Icons.folder),
                    onTap: () async {
                      String? result = await FileDownloader.pickDirectory(
                        initial: value,
                      );
                      if (result != null) {
                        unawaited(FileDownloader.forgetDirectory(value));
                        settings.downloadPath.value = result;
                      }
                    },
                  ),
                ),
              ValueListenableBuilder<bool>(
                valueListenable: settings.upvoteFavs,
                builder: (context, value, child) => SwitchListTile(
                  title: Text(context.tr('Upvote favorites')),
                  subtitle: Text(
                    value ? 'upvote and favorite' : 'favorite only',
                  ),
                  secondary: const Icon(Icons.arrow_upward),
                  value: value,
                  onChanged: (value) => settings.upvoteFavs.value = value,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: settings.swipeToClose,
                builder: (context, value, child) => SwitchListTile(
                  title: Text(context.tr('Swipe to close')),
                  subtitle: Text(
                    value ? 'drag down to close' : 'buttons and back gesture',
                  ),
                  secondary: const Icon(Icons.swipe_down),
                  value: value,
                  onChanged: (value) => settings.swipeToClose.value = value,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: settings.muteVideos,
                builder: (context, value, child) => SwitchListTile(
                  title: Text(context.tr('Video volume')),
                  subtitle: Text(value ? 'muted' : 'with sound'),
                  secondary: Icon(value ? Icons.volume_off : Icons.volume_up),
                  value: value,
                  onChanged: (value) => settings.muteVideos.value = value,
                ),
              ),
              ValueListenableBuilder<VideoResolution>(
                valueListenable: settings.videoResolution,
                builder: (context, value, child) => ListTile(
                  title: Text(context.tr('Video resolution')),
                  subtitle: Text(value.title),
                  leading: const Icon(Icons.video_settings),
                  onTap: () => showDialog(
                    context: context,
                    builder: (context) => SimpleDialog(
                      title: Text(context.tr('Video resolution')),
                      children: VideoResolution.values
                          .map(
                            (resolution) => ListTile(
                              title: Text(resolution.title),
                              onTap: () {
                                settings.videoResolution.value = resolution;
                                Navigator.of(context).maybePop();
                              },
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
              ),
              const Divider(),
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: context.tr('Notifications'),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: settings.notificationsEnabled,
                builder: (context, enabled, child) => SwitchListTile(
                  title: Text(context.tr('Notifications')),
                  subtitle: Text(
                    context.tr(
                      'Opt-in. Only tasks/events, artists, feeds and tags you mark with Notify me.',
                    ),
                  ),
                  secondary: const Icon(Icons.notifications),
                  value: enabled,
                  onChanged: (value) async {
                    if (value) {
                      final plugin = await NotificationHandler.of(
                        context,
                      ).notifications;
                      final granted = await TaskNotificationService(
                        plugin,
                      ).requestPermission();
                      if (!granted && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              context.tr(
                                'Notification permission was not granted.',
                              ),
                            ),
                          ),
                        );
                      }
                    }
                    settings.notificationsEnabled.value = value;
                  },
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: settings.notificationLarge,
                builder: (context, large, child) => SwitchListTile(
                  title: Text(context.tr('Large Notification')),
                  subtitle: Text(
                    large
                        ? 'Expanded, with the content image (hover, '
                              'feed or newest post)'
                        : 'Small, one line',
                  ),
                  secondary: const Icon(Icons.view_agenda),
                  value: large,
                  onChanged: (value) =>
                      settings.notificationLarge.value = value,
                ),
              ),
              ValueListenableBuilder<String>(
                valueListenable: settings.notificationSoundPath,
                builder: (context, path, child) => ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text(context.tr('Notification sound')),
                  subtitle: Text(
                    path.isEmpty ? 'Default sound' : path.split('/').last,
                  ),
                  trailing: path.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          tooltip: context.tr('Use default sound'),
                          onPressed: () =>
                              settings.notificationSoundPath.value = '',
                        ),
                  onTap: () async {
                    final result = await FilePicker.platform.pickFiles(
                      type: FileType.audio,
                    );
                    final picked = result?.files.single.path;
                    if (picked != null) {
                      settings.notificationSoundPath.value = picked;
                    }
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.notifications_active),
                title: Text(context.tr('Send test notification')),
                subtitle: Text(context.tr('Only while notifications are on')),
                onTap: () async {
                  if (!settings.notificationsEnabled.value) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          context.tr('Turn notifications on first.'),
                        ),
                      ),
                    );
                    return;
                  }
                  final plugin = await NotificationHandler.of(
                    context,
                  ).notifications;
                  await TaskNotificationService(plugin).showNow(
                    id: 700000001,
                    title: displayAppName.value,
                    body: 'Test notification',
                    globalEnabled: true,
                    identity: settings.identity.value,
                    style: settings.notificationLarge.value
                        ? NotificationStyle.large
                        : NotificationStyle.small,
                    soundPath: settings.notificationSoundPath.value,
                  );
                },
              ),
              const Divider(),
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: context.tr('Security'),
              ),
              if (PlatformCapabilities.hasSecureDisplay)
                ValueListenableBuilder<bool>(
                  valueListenable: settings.secureDisplay,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text(context.tr('Secure display')),
                    subtitle: Text(
                      value ? 'screen protected' : 'screen visible',
                    ),
                    secondary: const Icon(Icons.stop_screen_share_outlined),
                    value: value,
                    onChanged: (value) => settings.secureDisplay.value = value,
                  ),
                ),
              if (Platform.isAndroid)
                ValueListenableBuilder<bool>(
                  valueListenable: settings.incognitoKeyboard,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text(context.tr('Incognito keyboard')),
                    subtitle: Text(value ? 'enabled' : 'disabled'),
                    secondary: const Icon(Icons.keyboard),
                    value: value,
                    onChanged: (value) =>
                        settings.incognitoKeyboard.value = value,
                  ),
                ),
              ValueListenableBuilder<String?>(
                valueListenable: settings.appPin,
                builder: (context, value, child) => SwitchListTile(
                  title: Text(context.tr('PIN lock')),
                  subtitle: Text(
                    value != null ? 'PIN enabled' : 'PIN disabled',
                  ),
                  secondary: const Icon(Icons.pin),
                  value: value != null,
                  onChanged: (value) async {
                    if (value) {
                      String? pin = await choosePin(context);
                      if (pin != null) {
                        settings.appPin.value = pin;
                      }
                    } else {
                      settings.appPin.value = null;
                    }
                  },
                ),
              ),
              SubFuture<bool>(
                create: () => LocalAuthentication()
                    .getAvailableBiometrics()
                    .then((e) => e.isNotEmpty),
                builder: (context, snapshot) => ValueListenableBuilder<bool>(
                  valueListenable: settings.biometricAuth,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text(context.tr('Biometric lock')),
                    subtitle: Text(
                      value ? 'biometrics enabled' : 'biometrics disabled',
                    ),
                    secondary: const Icon(Icons.fingerprint),
                    value: value,
                    onChanged: (snapshot.data ?? false)
                        ? (value) => settings.biometricAuth.value = value
                        : null,
                  ),
                ),
              ),
              const Divider(),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'Dev Tools',
              ),
              DevToolsSettings(settings: settings),
              ValueListenableBuilder<bool>(
                valueListenable: settings.showDev,
                builder: (context, value, child) {
                  if (!value) return const SizedBox();
                  return SwitchListTile(
                    title: Text(context.tr('Developer mode')),
                    subtitle: Text(value ? 'options shown' : 'options hidden'),
                    secondary: const Icon(Icons.bug_report),
                    value: value,
                    onChanged: (value) => settings.showDev.value = value,
                  );
                },
              ),
              if (context.watch<Logs?>() != null) ...[
                Consumer<LogErrors>(
                  builder: (context, errors, child) => ListTile(
                    leading: const Icon(Icons.format_list_numbered),
                    title: Text(context.tr('Logs')),
                    subtitle: errors.isEmpty
                        ? null
                        : Text('${errors.length} errors logged'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (context) => const LogsPage()),
                    ),
                  ),
                ),
              ],
              // §381: shortcut beside Logs at the bottom of
              // Settings, opening the existing Database page
              // (sync / import / export live there).
              ListTile(
                leading: const Icon(Icons.sync_alt),
                title: Text(context.tr('Sync / Import / Export Data')),
                subtitle: Text(
                  context.tr('Database import/export, WebDAV and Google sync'),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const DatabaseManagementPage(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Task 13: enable/disable and reorder the drawer modes.
///
/// Every mode starts enabled. A disabled mode disappears from
/// the drawer switcher; disabling the current mode falls back
/// to the first enabled one, and the last enabled mode cannot
/// be turned off (its switch is disabled), so the drawer always
/// has a mode to show. Rows reorder by dragging the handle,
/// the same interaction as the Journal blocks
/// ([ReorderableListView] + [ReorderableDragStartListener] with
/// [Icons.drag_handle]); order and enabled set persist in
/// [Settings]. The global viewers are not modes: they stay
/// always available and their switch is locked on.
class DrawerModesSettings extends StatelessWidget {
  const DrawerModesSettings({super.key, required this.settings});

  final Settings settings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        settings.drawerMode,
        settings.disabledDrawerModes,
        settings.drawerModeOrder,
      ]),
      builder: (context, child) {
        final List<DrawerMode> ordered = settings.orderedDrawerModes;
        final bool onlyOneEnabled = settings.enabledDrawerModes.length <= 1;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  context.tr(
                    'Drag to reorder the modes in the drawer. Turned-off modes are hidden there.',
                  ),
                ),
              ),
            ),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: ordered.length,
              onReorderItem: settings.reorderDrawerModes,
              itemBuilder: (context, index) {
                final DrawerMode mode = ordered[index];
                final bool enabled = settings.isDrawerModeEnabled(mode);
                final bool current = settings.drawerMode.value == mode;
                final bool locked = enabled && onlyOneEnabled;
                return ListTile(
                  key: ValueKey('drawer-mode-${mode.name}'),
                  leading: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                      Icon(enabled ? mode.icon : mode.outlinedIcon),
                    ],
                  ),
                  title: Text(context.tr(mode.label)),
                  subtitle: Text(
                    locked
                        ? 'At least one mode must stay enabled'
                        : current
                        ? 'Current mode'
                        : enabled
                        ? 'Shown in the drawer'
                        : 'Hidden from the drawer',
                  ),
                  trailing: Switch(
                    value: enabled,
                    onChanged: locked
                        ? null
                        : (value) => settings.setDrawerModeEnabled(mode, value),
                  ),
                );
              },
            ),
            ListTile(
              leading: Icon(Icons.visibility_outlined),
              title: Text(context.tr('Global viewers')),
              subtitle: Text(
                context.tr(
                  'Image, video and reading viewers are always available and cannot be turned off',
                ),
              ),
              trailing: Switch(value: true, onChanged: null),
            ),
          ],
        );
      },
    );
  }
}
