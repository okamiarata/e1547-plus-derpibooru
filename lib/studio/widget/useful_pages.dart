import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The Useful Pages grid: the user's own saved links (table
/// `useful_pages`, schema v18), in the drawer just above
/// Settings and About, in every mode.
///
/// A grid of cards in the gallery style (like the Custom
/// Templates mosaic): each card shows the page's favicon, its
/// title, its category and its description. Tapping a card opens
/// its URL in the browser; edit and delete live in the card's
/// menu. The list starts empty — no seed entries (Okami
/// configures it later).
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
    final Future<List<UsefulPage>> pagesFuture = _repository.all();
    // A block body, not `() => _pagesFuture = pagesFuture`: the
    // assignment expression itself evaluates to the Future, so an
    // arrow closure would return it and trip setState's
    // "callback argument returned a Future" assertion.
    setState(() {
      _pagesFuture = pagesFuture;
    });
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
      // Sections keep the menu button: the drawer lives on this page.
      drawer: const RouterDrawer(),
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
              // A grid, not a list: one card per page, in the
              // gallery style (like the Custom Templates mosaic).
              return Padding(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (present.length > 1) ...[
                      Wrap(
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
                      const SizedBox(height: 8),
                    ],
                    Expanded(
                      child: GridView.builder(
                        padding: EdgeInsets.zero,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 0.75,
                            ),
                        itemCount: visible.length,
                        itemBuilder: (context, index) =>
                            _pageCard(visible[index]),
                      ),
                    ),
                  ],
                ),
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

  /// One page as a grid card: its favicon large on top, then
  /// its title, category and description. Tapping opens the URL;
  /// edit and delete live in the card's menu.
  Widget _pageCard(UsefulPage page) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => launch(page.url),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Center(child: _favicon(page)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          page.title,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Page actions',
                        onSelected: (String action) async {
                          switch (action) {
                            case 'edit':
                              _showEditDialog(page);
                            case 'nsfw':
                              await ContentMarks.instance.toggleElementNsfw(
                                'useful:${page.id}',
                              );
                            case 'delete':
                              await _deletePage(page);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'nsfw',
                            child: Text(
                              ContentMarks.instance.isElementNsfw(
                                    'useful:${page.id}',
                                  )
                                  ? 'Unmark NSFW'
                                  : 'Mark NSFW',
                            ),
                          ),
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ],
                  ),
                  Text(
                    page.category.label,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (page.description.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      page.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The page's favicon (its own `/favicon.ico`), large and
  /// centered. Any page without a reachable favicon shows the
  /// link icon instead — never a broken tile.
  Widget _favicon(UsefulPage page) {
    final String? faviconUrl = usefulPageFaviconUrl(page.url);
    if (faviconUrl == null) return _faviconFallback();
    return CachedNetworkImage(
      imageUrl: faviconUrl,
      width: 64,
      height: 64,
      fit: BoxFit.contain,
      cacheManager: context.read<BaseCacheManager>(),
      placeholder: (context, url) => _faviconFallback(),
      errorWidget: (context, url, error) => _faviconFallback(),
    );
  }

  Widget _faviconFallback() => const Icon(Icons.link, size: 48);

  Future<void> _deletePage(UsefulPage page) async {
    await _repository.delete(page.id!);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Deleted ${page.title}')));
    }
  }

  Future<void> _showEditDialog(UsefulPage? page) async {
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _UsefulPageEditDialog(page: page, repository: _repository),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(page == null ? 'Page added' : 'Page updated')),
      );
    }
  }
}

/// The add/edit dialog for one useful page. A StatefulWidget so
/// the text controllers live as long as the dialog route does:
/// they must NOT be disposed when Save pops the route, because
/// the route's exit transition still rebuilds the dialog's
/// fields afterwards — disposing them on pop throws "used after
/// being disposed" during the transition (and the save itself
/// triggers a page refresh while the dialog is still open).
class _UsefulPageEditDialog extends StatefulWidget {
  const _UsefulPageEditDialog({required this.page, required this.repository});

  final UsefulPage? page;
  final UsefulPagesRepository repository;

  @override
  State<_UsefulPageEditDialog> createState() => _UsefulPageEditDialogState();
}

class _UsefulPageEditDialogState extends State<_UsefulPageEditDialog> {
  late final TextEditingController _titleController = TextEditingController(
    text: widget.page?.title,
  );
  late final TextEditingController _urlController = TextEditingController(
    text: widget.page?.url,
  );
  late final TextEditingController _descriptionController =
      TextEditingController(text: widget.page?.description);
  late UsefulPageCategory _category =
      widget.page?.category ?? UsefulPageCategory.other;
  String? _error;
  late bool _nsfw =
      widget.page?.id != null &&
      ContentMarks.instance.isElementNsfw('useful:${widget.page!.id}');

  @override
  void dispose() {
    _titleController.dispose();
    _urlController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    String url = _urlController.text.trim();
    if (title.isEmpty || url.isEmpty) {
      setState(() => _error = 'A title and a URL are needed.');
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    if (Uri.tryParse(url) == null) {
      setState(() => _error = 'That URL does not look valid.');
      return;
    }
    if (widget.page == null) {
      final int newId = await widget.repository.insert(
        UsefulPage(
          title: title,
          url: url,
          category: _category,
          description: _descriptionController.text.trim(),
        ),
      );
      await ContentMarks.instance.setElementNsfw('useful:$newId', _nsfw);
    } else {
      await widget.repository.update(
        widget.page!.copyWith(
          title: title,
          url: url,
          category: _category,
          description: _descriptionController.text.trim(),
        ),
      );
    }
    if (widget.page?.id != null)
      await ContentMarks.instance.setElementNsfw(
        'useful:${widget.page!.id}',
        _nsfw,
      );
    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final UsefulPage? page = widget.page;
    return AlertDialog(
      title: Text(page == null ? 'Add a page' : 'Edit page'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'Title',
              hintText: 'WikiFur',
              border: OutlineInputBorder(),
            ),
            autofocus: page == null,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _urlController,
            decoration: const InputDecoration(
              labelText: 'URL',
              hintText: 'https://en.wikifur.com',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descriptionController,
            decoration: const InputDecoration(
              labelText: 'Description',
              hintText: 'What this page is',
              border: OutlineInputBorder(),
            ),
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<UsefulPageCategory>(
            initialValue: _category,
            decoration: const InputDecoration(
              labelText: 'Category',
              border: OutlineInputBorder(),
            ),
            items: UsefulPageCategory.values
                .map(
                  (value) =>
                      DropdownMenuItem(value: value, child: Text(value.label)),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() => _category = value);
              }
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: _nsfw,
              onChanged: (v) => setState(() => _nsfw = v ?? false),
            ),
            const Text('NSFW'),
          ],
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
