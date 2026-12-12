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
              leading: IdentityAvatar(identity.id),
              title: Text(identity.usernameOrAnon),
              onTap: () {
                context.read<IdentityClient>().activate(identity.id);
                Navigator.of(context).maybePop();
              },
              trailing: PopupMenuButton<VoidCallback>(
                icon: const Dimmed(child: Icon(Icons.more_vert)),
                onSelected: (value) => value(),
                itemBuilder: (context) => [
                  PopupMenuTile(
                    title: 'Edit',
                    icon: Icons.edit,
                    value: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => IdentityPage(identity: identity),
                      ),
                    ),
                  ),
                  // Manual source marks (§108): automatic NSFW is
                  // only F-List/Pixiv R-18 and automatic AI only
                  // blep.art/Tantabus; anything else is marked
                  // here by the user.
                  if (!isNsfwClassifiedSourceHost(identity.host))
                    PopupMenuTile(
                      title:
                          ContentMarks.instance.isSourceMarked(
                            identity.host,
                            ai: false,
                          )
                          ? 'Unmark source NSFW'
                          : 'Mark source NSFW',
                      icon: Icons.explicit,
                      value: () => ContentMarks.instance.toggleSourceMark(
                        identity.host,
                        ai: false,
                      ),
                    ),
                  if (!isAiSourceHost(identity.host))
                    PopupMenuTile(
                      title:
                          ContentMarks.instance.isSourceMarked(
                            identity.host,
                            ai: true,
                          )
                          ? 'Unmark source AI'
                          : 'Mark source AI',
                      icon: Icons.smart_toy,
                      value: () => ContentMarks.instance.toggleSourceMark(
                        identity.host,
                        ai: true,
                      ),
                    ),
                  PopupMenuTile(
                    title: 'Remove',
                    icon: Icons.delete,
                    value: () => showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Remove account?'),
                        content: const Text(
                          'All its data will be permanently removed, including history and follows.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: Navigator.of(context).maybePop,
                            child: const Text('CANCEL'),
                          ),
                          ElevatedButton(
                            child: const Text('REMOVE'),
                            onPressed: () {
                              Navigator.of(context).maybePop();
                              final storage = context.read<AppStorage>();
                              context.read<IdentityClient>().remove(identity);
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
            ),
          ),
        ],
      ),
    );
  }

  Widget form(BuildContext context, List<Identity> identities) {
    return ValueListenableBuilder<bool>(
      valueListenable: context.read<Settings>().hideNsfwPublished,
      builder: (context, hideNsfw, _) => AccountsCategoryList(
        identities: identities,
        hideNsfwSources: hideNsfw,
        tileBuilder: (context, identity) => tile(context, identity),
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
                      const IconMessage(
                        icon: Icon(Icons.warning_amber),
                        title: Text('Failed to load identities'),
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
  });

  final List<Identity> identities;

  /// Global NSFW switch off (§111): exclusively-NSFW and
  /// manually NSFW-marked sources are hidden here too.
  /// Accounts are kept; they reappear with NSFW on.
  final bool hideNsfwSources;
  final Widget Function(BuildContext context, Identity identity) tileBuilder;

  @override
  Widget build(BuildContext context) {
    final List<Identity> visible = hideNsfwSources
        ? identities
              .where(
                (identity) => !sourceHiddenWhenNsfwOff(
                  identity.host,
                  manualNsfw: ContentMarks.instance.isSourceMarked(
                    identity.host,
                    ai: false,
                  ),
                ),
              )
              .toList()
        : identities;
    final grouped = groupIdentitiesByCategory(visible);
    return ValueListenableBuilder<int>(
      valueListenable: ContentMarks.instance.version,
      builder: (context, _, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Accounts',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          for (final MapEntry(key: category, value: hosts)
              in grouped.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 2),
              child: Text(
                category.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final MapEntry(key: host, value: group) in hosts.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      linkToDisplay(host),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    if (sourceMarksLabel(
                          host,
                          manualNsfw: ContentMarks.instance.isSourceMarked(
                            host,
                            ai: false,
                          ),
                          manualAi: ContentMarks.instance.isSourceMarked(
                            host,
                            ai: true,
                          ),
                        )
                        case final String marks)
                      Text(
                        marks,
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
      ),
    );
  }
}
