import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The Useful Pages list: the user's own saved links (table
/// `useful_pages`, schema v16), in the drawer just above
/// Settings and About, in every mode.
///
/// v1 is a plain local list: add / edit / delete, title + URL +
/// category (Furry / Brony / Other). The list starts empty — no
/// seed entries (Okami configures it later). Tapping a page
/// opens its URL in the browser.
class UsefulPagesPage extends StatefulWidget {
  const UsefulPagesPage({super.key});

  @override
  State<UsefulPagesPage> createState() => _UsefulPagesPageState();
}

class _UsefulPagesPageState extends State<UsefulPagesPage> {
  late final UsefulPagesRepository _repository = UsefulPagesRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<UsefulPage>> _pagesFuture = _repository.all();

  UsefulPageCategory? _filter;

  @override
  void initState() {
    super.initState();
    UsefulPagesRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    UsefulPagesRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _pagesFuture = _repository.all());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Useful Pages'),
          actions: [
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: 'Add a page',
              onPressed: () => _showEditDialog(null),
            ),
          ],
        ),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: UsefulPagesRepository.version,
          builder: (context, _, _) => FutureBuilder<List<UsefulPage>>(
            future: _pagesFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load the useful pages'),
                );
              }
              final List<UsefulPage> pages = snapshot.data ?? const [];
              if (pages.isEmpty) {
                return _emptyState();
              }
              final List<UsefulPage> visible = _filter == null
                  ? pages
                  : pages.where((page) => page.category == _filter).toList();
              final List<UsefulPageCategory> present = pages
                  .map((page) => page.category)
                  .toSet()
                  .toList();
              return ListView(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  if (present.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('All'),
                            selected: _filter == null,
                            onSelected: (_) => setState(() => _filter = null),
                          ),
                          for (final UsefulPageCategory category
                              in UsefulPageCategory.values)
                            if (present.contains(category))
                              ChoiceChip(
                                label: Text(category.label),
                                selected: _filter == category,
                                onSelected: (_) =>
                                    setState(() => _filter = category),
                              ),
                        ],
                      ),
                    ),
                  for (final UsefulPage page in visible)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.link),
                        title: Text(page.title),
                        subtitle: Text(
                          '${page.category.label} • ${page.url}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => launch(page.url),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit),
                              tooltip: 'Edit page',
                              onPressed: () => _showEditDialog(page),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete),
                              tooltip: 'Delete page',
                              onPressed: () async {
                                await _repository.delete(page.id!);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Deleted ${page.title}'),
                                    ),
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bookmark_add, size: 48),
            const SizedBox(height: 16),
            const Text(
              'No useful pages yet',
              style: TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Save the pages you keep coming back to — a wiki, a '
              'reference, a community site — with a title and a '
              'category, and open them from here.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _showEditDialog(null),
              icon: const Icon(Icons.add),
              label: const Text('Add a page'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditDialog(UsefulPage? page) async {
    final TextEditingController titleController = TextEditingController(
      text: page?.title,
    );
    final TextEditingController urlController = TextEditingController(
      text: page?.url,
    );
    UsefulPageCategory category = page?.category ?? UsefulPageCategory.other;
    String? error;
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(page == null ? 'Add a page' : 'Edit page'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  hintText: 'WikiFur',
                  border: OutlineInputBorder(),
                ),
                autofocus: page == null,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlController,
                decoration: const InputDecoration(
                  labelText: 'URL',
                  hintText: 'https://en.wikifur.com',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<UsefulPageCategory>(
                initialValue: category,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                ),
                items: UsefulPageCategory.values
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        child: Text(value.label),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => category = value);
                  }
                },
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final String title = titleController.text.trim();
                String url = urlController.text.trim();
                if (title.isEmpty || url.isEmpty) {
                  setDialogState(() => error = 'A title and a URL are needed.');
                  return;
                }
                if (!url.startsWith('http://') && !url.startsWith('https://')) {
                  url = 'https://$url';
                }
                if (Uri.tryParse(url) == null) {
                  setDialogState(() => error = 'That URL does not look valid.');
                  return;
                }
                if (page == null) {
                  await _repository.insert(
                    UsefulPage(title: title, url: url, category: category),
                  );
                } else {
                  await _repository.update(
                    page.copyWith(title: title, url: url, category: category),
                  );
                }
                if (context.mounted) {
                  Navigator.of(context).pop(true);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    urlController.dispose();
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(page == null ? 'Page added' : 'Page updated')),
      );
    }
  }
}
