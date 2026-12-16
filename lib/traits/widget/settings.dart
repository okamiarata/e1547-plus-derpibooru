import 'package:e1547/client/client.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

/// Local NSFW / AI Content mark sections (Settings →
/// Blacklist): tags and artists marked in FluffyHoofs only.
/// Editing here never writes to the source account or its
/// real blacklist; entries sync with the tag/artist About
/// mark buttons through [ContentMarks].
class LocalMarksSections extends StatelessWidget {
  const LocalMarksSections({super.key, required this.host});

  final String host;

  @override
  Widget build(BuildContext context) {
    final ContentMarks marks = ContentMarks.instance;
    return ValueListenableBuilder<int>(
      valueListenable: marks.version,
      builder: (context, _, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final bool ai in const [false, true]) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Text(
                ai ? 'AI Content' : 'NSFW',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                context.tr(
                  'Local to FluffyHoofs only — never saved to your account.',
                ),
              ),
            ),
            for (final String entry in marks.markedTags(ai: ai))
              ListTile(
                leading: const Icon(Icons.label_outline),
                title: Text(entry.split('|').last),
                subtitle: Text('Tag · ${entry.split('|').first}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => marks.toggleTag(
                    host: entry.split('|').first,
                    tag: entry.split('|').last,
                    ai: ai,
                  ),
                ),
              ),
            for (final String entry in marks.markedPools(ai: ai))
              ListTile(
                leading: const Icon(Icons.auto_stories),
                title: Text(entry.split('|').last),
                subtitle: Text('Pool · ${entry.split('|').first}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => marks.togglePool(
                    host: entry.split('|').first,
                    poolKey: entry.split('|').last,
                    ai: ai,
                  ),
                ),
              ),
            for (final String entry in marks.markedArtists(ai: ai))
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(entry.split('|').last),
                subtitle: Text('Artist · ${entry.split('|').first}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => marks.toggleArtist(
                    host: entry.split('|').first,
                    artist: entry.split('|').last,
                    ai: ai,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text(context.tr('Add tag')),
                    onPressed: () => _add(context, ai: ai, artist: false),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.person_add_alt),
                    label: Text(context.tr('Add artist')),
                    onPressed: () => _add(context, ai: ai, artist: true),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _add(
    BuildContext context, {
    required bool ai,
    required bool artist,
  }) async {
    final TextEditingController controller = TextEditingController();
    final String? value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Mark ${artist ? 'artist' : 'tag'} as ${ai ? 'AI' : 'NSFW'}',
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: artist ? 'Artist name' : 'Tag',
            helperText: 'On $host, local to FluffyHoofs only',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(context.tr('Mark')),
          ),
        ],
      ),
    );
    if (value == null || value.isEmpty) return;
    final ContentMarks marks = ContentMarks.instance;
    if (artist) {
      if (!marks.isArtistMarked(host: host, artist: value, ai: ai)) {
        await marks.toggleArtist(host: host, artist: value, ai: ai);
      }
    } else if (!marks.isTagMarked(host: host, tag: value, ai: ai)) {
      await marks.toggleTag(host: host, tag: value, ai: ai);
    }
  }
}

class DenyListPage extends StatelessWidget {
  const DenyListPage({super.key});

  @override
  Widget build(BuildContext context) {
    Widget buildEditTextField(
      BuildContext context, {
      required String title,
      required SubmitString submit,
      String? value,
    }) => Material(
      child: ControlledTextWrapper(
        textController: TextEditingController(text: value),
        submit: submit,
        builder: (context, controller, submit) => TagInput(
          controller: controller,
          decoration: const InputDecoration(suffix: PromptTextFieldSuffix()),
          textInputAction: TextInputAction.done,
          direction: VerticalDirection.up,
          labelText: title,
          submit: submit,
          readOnly: PromptActions.of(context).isLoading,
        ),
      ),
    );

    return PromptActions(
      child: LimitedWidthLayout(
        child: Consumer<Client>(
          builder: (context, client, child) => ValueListenableBuilder(
            valueListenable: client.traits,
            builder: (context, traits, child) {
              List<String> denylist = traits.denylist.toList();
              return AdaptiveScaffold(
                appBar: DefaultAppBar(
                  title: Text(context.tr('Blacklist')),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.edit),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const DenyListEditor(),
                        ),
                      ),
                    ),
                  ],
                ),
                floatingActionButton: PromptFab(
                  builder: (context) => buildEditTextField(
                    context,
                    title: context.tr('Add tag'),
                    submit: (value) async {
                      value = value.trim();
                      if (value.isEmpty) return;
                      try {
                        await client.accounts.push(
                          traits: traits.copyWith(
                            denylist: denylist..add(value),
                          ),
                        );
                      } on ClientException {
                        throw const ActionControllerException(
                          message: 'Failed to update blacklist!',
                        );
                      }
                    },
                  ),
                  icon: const Icon(Icons.add),
                ),
                body: PullToRefresh(
                  onRefresh: () async {
                    await client.accounts.pull();
                  },
                  child: ListView(
                    primary: true,
                    padding: defaultActionListPadding.add(
                      LimitedWidthLayout.of(context).padding,
                    ),
                    children: [
                      if (denylist.isEmpty)
                        Padding(
                          padding: EdgeInsets.all(24),
                          child: IconMessage(
                            icon: Icon(Icons.check),
                            title: Text(context.tr('Your blacklist is empty')),
                          ),
                        ),
                      for (int index = 0; index < denylist.length; index++)
                        DenylistTile(
                          tag: denylist[index],
                          onEdit: () {
                            String tag = denylist[index];
                            PromptActions.of(context).show(
                              context,
                              buildEditTextField(
                                context,
                                value: tag,
                                title: context.tr('Edit tag'),
                                submit: (value) async {
                                  value = value.trim();
                                  try {
                                    if (value.isEmpty) {
                                      await client.accounts.push(
                                        traits: traits.copyWith(
                                          denylist: List.of(denylist)
                                            ..remove(tag),
                                        ),
                                      );
                                    } else {
                                      await client.accounts.push(
                                        traits: traits.copyWith(
                                          denylist: List.of(denylist)
                                            ..[denylist.indexOf(tag)] = value,
                                        ),
                                      );
                                    }
                                  } on ClientException {
                                    throw const ActionControllerException(
                                      message: 'Failed to update blacklist!',
                                    );
                                  }
                                },
                              ),
                            );
                          },
                          onDelete: () => client.accounts.push(
                            traits: traits.copyWith(
                              denylist: denylist..remove(denylist[index]),
                            ),
                          ),
                        ),
                      LocalMarksSections(host: client.identity.host),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
