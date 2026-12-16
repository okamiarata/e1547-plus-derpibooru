import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

class IdentitiesPage extends StatelessWidget {
  const IdentitiesPage({super.key});

  Widget tile(BuildContext context, Identity identity) {
    bool selected = context.watch<IdentityClient>().identity == identity;
    return ValueListenableBuilder<int>(
      valueListenable: ContentMarks.instance.version,
      builder: (context, _, _) => Row(
        children: [
          Container(
            height: 8,
            width: 8,
            decoration: BoxDecoration(
              color: selected ? Theme.of(context).colorScheme.primary : null,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: ListTile(
              leading: IdentityAvatar(identity),
              title: Text(identity.usernameOrAnon),
              subtitle: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SiteFavicon(url: identity.host, size: 16),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      linkToDisplay(identity.host),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (identitySourceKind(identity) case final kind?) ...[
                    const SizedBox(width: 6),
                    DevSourceLabel(kind: kind),
                  ],
                ],
              ),
              onTap: () {
                context.read<IdentityClient>().activate(identity.id);
                Navigator.of(context).maybePop();
              },
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IdentitySessionWarning(identity: identity),
                  PopupMenuButton<VoidCallback>(
                    icon: const Dimmed(child: Icon(Icons.more_vert)),
                    onSelected: (value) => value(),
                    itemBuilder: (context) => [
                      // §273: Pin at top puts the source in the
                      // Pinned section above the categories, in
                      // Manage accounts and the source selector.
                      PopupMenuTile(
                        title:
                            context.read<Settings>().isIdentityPinned(
                              identity.id,
                            )
                            ? 'Unpin'
                            : 'Pin at top',
                        icon: Icons.push_pin_outlined,
                        value: () => context
                            .read<Settings>()
                            .toggleIdentityPinned(identity.id),
                      ),
                      if (!identityIsGuest(identity))
                        PopupMenuTile(
                          title: context.tr('Refresh profile image'),
                          icon: Icons.refresh,
                          value: () => IdentityAvatarRefresh.ensure(context, [
                            identity,
                          ], force: true),
                        ),
                      PopupMenuTile(
                        title: context.tr(
                          'Add shortcut to home screen / desktop',
                        ),
                        icon: Icons.add_to_home_screen,
                        value: () => createSourceShortcut(context, identity),
                      ),
                      PopupMenuTile(
                        title: context.tr('Edit'),
                        icon: Icons.edit,
                        value: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                IdentityPage(identity: identity),
                          ),
                        ),
                      ),
                      // The two source checkboxes (§119): NSFW
                      // and AI, defaults by source, either one
                      // switchable by hand.
                      CheckedPopupMenuItem<VoidCallback>(
                        checked: sourceNsfwChecked(identity.host),
                        value: () => ContentMarks.instance.setSourceMark(
                          identity.host,
                          ai: false,
                          marked: !sourceNsfwChecked(identity.host),
                        ),
                        child: const Text('NSFW'),
                      ),
                      CheckedPopupMenuItem<VoidCallback>(
                        checked: sourceAiChecked(identity.host),
                        value: () => ContentMarks.instance.setSourceMark(
                          identity.host,
                          ai: true,
                          marked: !sourceAiChecked(identity.host),
                        ),
                        child: Text(context.tr('AI')),
                      ),
                      PopupMenuTile(
                        title: context.tr('Remove'),
                        icon: Icons.delete,
                        value: () => showDialog(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: Text(context.tr('Remove account?')),
                            content: Text(
                              context.tr(
                                'All its data will be permanently removed, including history and follows.',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: Navigator.of(context).maybePop,
                                child: Text(context.tr('CANCEL')),
                              ),
                              ElevatedButton(
                                child: Text(context.tr('REMOVE')),
                                onPressed: () {
                                  Navigator.of(context).maybePop();
                                  final storage = context.read<AppStorage>();
                                  context.read<IdentityClient>().remove(
                                    identity,
                                  );
                                  removeIdentityQueries(
                                    cache: storage.queryCache,
                                    database: storage.sqlite,
                                    identity: identity.id,
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget form(BuildContext context, List<Identity> identities) {
    // §361: persisted avatars paint instantly; missing/stale
    // ones refresh in the background without blocking.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) IdentityAvatarRefresh.ensure(context, identities);
    });
    final Settings settings = context.read<Settings>();
    return ValueListenableBuilder<bool>(
      valueListenable: settings.hideNsfwPublished,
      builder: (context, hideNsfw, _) => ValueListenableBuilder<List<String>>(
        valueListenable: settings.pinnedIdentities,
        builder: (context, pins, _) => AccountsCategoryList(
          identities: identities,
          hideNsfwSources: hideNsfw,
          pinnedIds: pins,
          tileBuilder: (context, identity) => tile(context, identity),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubStream(
      create: () => context.watch<IdentityClient>().all().stream,
      builder: (context, snapshot) => LimitedWidthLayout.builder(
        builder: (context) {
          List<Identity>? identities = snapshot.data;
          return Scaffold(
            appBar: const TransparentAppBar(
              child: DefaultAppBar(
                leading: PageCloseButton(),
                showIdentitySwitcher: false,
              ),
            ),
            floatingActionButtonLocation: Handedness.of(
              context,
            ).floatingActionButtonLocation,
            floatingActionButton: identities != null
                ? FloatingActionButton(
                    child: const Icon(Icons.add),
                    onPressed: () => showAddSourceSheet(context),
                  )
                : null,
            body: LimitedWidthLayout.builder(
              maxWidth: 520,
              builder: (context) => Center(
                child: ListView(
                  padding: LimitedWidthLayout.of(
                    context,
                  ).padding.add(defaultActionListPadding),
                  shrinkWrap: true,
                  children: [
                    if (identities == null)
                      const Center(child: HexagonalLoadingIndicator())
                    else if (snapshot.hasError)
                      IconMessage(
                        icon: Icon(Icons.warning_amber),
                        title: Text(context.tr('Failed to load identities')),
                      )
                    else
                      form(context, identities),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Accounts organized by category (Okami 2026-12-12): Furry,
/// Brony, Commissions / Shop, Characters, General — sources
/// alphabetical inside each category, and a source classified
/// NSFW marked under its name in the theme accent color.
class AccountsCategoryList extends StatelessWidget {
  const AccountsCategoryList({
    super.key,
    required this.identities,
    required this.tileBuilder,
    this.hideNsfwSources = false,
    this.pinnedIds = const [],
  });

  final List<Identity> identities;

  /// Global NSFW switch off (§111): sources with the NSFW
  /// checkbox on are hidden here too. Accounts are kept;
  /// they reappear with NSFW on.
  final bool hideNsfwSources;

  /// §273: identity ids pinned at top, in pin order; they
  /// show in a Pinned section above the categories and are
  /// not repeated inside them.
  final List<String> pinnedIds;
  final Widget Function(BuildContext context, Identity identity) tileBuilder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: ContentMarks.instance.version,
      builder: (context, _, _) {
        final List<Identity> visible = hideNsfwSources
            ? identities
                  .where((identity) => !sourceHiddenWhenNsfwOff(identity.host))
                  .toList()
            : identities;
        final Set<String> pins = pinnedIds.toSet();
        final List<Identity> pinned = [
          for (final String id in pinnedIds)
            ...visible.where((identity) => identity.id.toString() == id),
        ];
        final grouped = groupIdentitiesByCategory([
          for (final Identity identity in visible)
            if (!pins.contains(identity.id.toString())) identity,
        ]);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                context.tr('Accounts'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (pinned.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 2),
                child: Text(
                  context.tr('Pinned'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final Identity identity in pinned)
                tileBuilder(context, identity),
            ],
            for (final MapEntry(key: category, value: hosts)
                in grouped.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 2),
                child: Text(
                  category.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final MapEntry(key: host, value: group)
                  in hosts.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SiteFavicon(url: host, size: 20),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              linkToDisplay(host),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                            ),
                          ),
                          if (group
                                  .map(identitySourceKind)
                                  .whereType<IdentitySourceKind>()
                                  .firstOrNull
                              case final kind?) ...[
                            const SizedBox(width: 6),
                            DevSourceLabel(kind: kind),
                          ],
                        ],
                      ),
                      Text(
                        sourceMarksLabel(host),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                for (final identity in group) tileBuilder(context, identity),
              ],
            ],
          ],
        );
      },
    );
  }
}
