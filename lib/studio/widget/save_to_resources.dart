import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/task6.dart';
import 'package:e1547/studio/widget/task6.dart' show resourceKindIcon;
import 'package:flutter/material.dart';

/// §478: an itch.io project saved into Resources, choosing
/// the category first. The dialog picks the Resources kind
/// (Tool/App/Game/Download/Extension/Mod/Other, preselected
/// from the project classification) and a free-form
/// category (existing categories offered as chips), then
/// catalogues title, project URL, cover, creator, tags,
/// price and NSFW from the post. Saving the same project
/// again updates its entry in place (dedupe by URL), never
/// duplicates it.

/// Resources kind suggested by an itch.io post's tags
/// (classification/genre slugs ride in `general`).
ResourceKind itchResourceKind(Post post) {
  final Set<String> tags = {
    for (final String t in post.tags['general'] ?? const <String>[])
      t.toLowerCase(),
  };
  if (tags.contains('tool') || tags.contains('tools')) {
    return ResourceKind.tool;
  }
  if (tags.contains('assets') || tags.contains('asset')) {
    return ResourceKind.download;
  }
  if (tags.contains('mod') || tags.contains('mods')) return ResourceKind.mod;
  if (tags.contains('app') || tags.contains('apps')) return ResourceKind.app;
  // itch.io projects are games unless classified otherwise.
  return ResourceKind.game;
}

String _itchPrice(Post post) {
  for (final String line in post.description.split('\n')) {
    if (line.startsWith('Price: ')) return line.substring(7).trim();
  }
  return '';
}

StudioResource itchResourceFromPost(
  Post post, {
  required String title,
  required String url,
  required ResourceKind kind,
  required String category,
}) => StudioResource(
  kind: kind,
  title: title,
  url: url,
  description: post.description,
  category: category,
  tags: [
    for (final String t in post.tags['general'] ?? const <String>[])
      if (t != 'itch_project') t.replaceAll('_', ' '),
  ],
  author: post.uploaderName ?? '',
  price: _itchPrice(post),
  imageUrl: post.preview ?? post.sample ?? post.file ?? '',
  nsfw: post.rating != Rating.s,
);

/// Shows the category picker and saves every post.
/// Returns how many entries were added/updated, or null
/// when cancelled.
Future<int?> showSaveItchToResources(
  BuildContext context, {
  required List<({Post post, String title, String url})> items,
}) async {
  if (items.isEmpty) return null;
  final Task6Repository repo = Task6Repository(
    database: context.read<AppStorage>().sqlite,
  );
  final List<StudioResource> existing = await repo.allResources();
  if (!context.mounted) return null;
  final List<String> categories = {
    for (final StudioResource r in existing)
      if (r.category.trim().isNotEmpty) r.category.trim(),
  }.toList()..sort();
  final ({ResourceKind kind, String category})? choice =
      await showDialog<({ResourceKind kind, String category})>(
        context: context,
        builder: (context) => _SaveToResourcesDialog(
          count: items.length,
          initialKind: itchResourceKind(items.first.post),
          categories: categories,
        ),
      );
  if (choice == null) return null;
  final result = await repo.importResources([
    for (final item in items)
      itchResourceFromPost(
        item.post,
        title: item.title,
        url: item.url,
        kind: choice.kind,
        category: choice.category,
      ),
  ]);
  return result.added + result.updated;
}

class _SaveToResourcesDialog extends StatefulWidget {
  const _SaveToResourcesDialog({
    required this.count,
    required this.initialKind,
    required this.categories,
  });

  final int count;
  final ResourceKind initialKind;
  final List<String> categories;

  @override
  State<_SaveToResourcesDialog> createState() => _SaveToResourcesDialogState();
}

class _SaveToResourcesDialogState extends State<_SaveToResourcesDialog> {
  late ResourceKind _kind = widget.initialKind;
  final TextEditingController _category = TextEditingController();

  @override
  void dispose() {
    _category.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Save to Resources')),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.count == 1
                    ? 'Choose the category for this itch.io '
                          'project in Resources.'
                    : 'Choose the category for these '
                          '${widget.count} itch.io projects in '
                          'Resources.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ResourceKind kind in ResourceKind.values)
                    ChoiceChip(
                      avatar: Icon(resourceKindIcon(kind), size: 18),
                      label: Text(kind.label),
                      selected: _kind == kind,
                      onSelected: (_) => setState(() => _kind = kind),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _category,
                decoration: InputDecoration(
                  labelText: 'Category',
                  hintText: context.tr('Drawing, Fursuit, Games…'),
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.categories.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final String category in widget.categories)
                      ActionChip(
                        label: Text(category),
                        onPressed: () =>
                            setState(() => _category.text = category),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(
            context,
          ).pop((kind: _kind, category: _category.text.trim())),
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}
