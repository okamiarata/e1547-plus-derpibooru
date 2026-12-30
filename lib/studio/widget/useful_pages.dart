import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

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

  late Future<List<UsefulPage>> _pagesFuture = _load();

  Future<List<UsefulPage>> _load() async {
    await ensureUsefulSeed372(_repository.database);
    await ensureUsefulSeed1187(_repository.database);
    return _repository.all();
  }

  /// Effective-category filter (§175): built-in labels and the
  /// user's own categories share one filter row.
  String? _filter;
  UsefulSectionKind _section = UsefulSectionKind.sites;
  UsefulAudience? _audience;
  bool _sectionTouched = false;
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    UsefulPagesRepository.version.addListener(_refresh);
    // List imports write through Task6Repository.
    Task6Repository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    UsefulPagesRepository.version.removeListener(_refresh);
    Task6Repository.version.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    final Future<List<UsefulPage>> pagesFuture = _load();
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
          title: const Text('Useful Sites / Pages'),
          actions: [
            IconButton(
              icon: const Icon(Icons.playlist_add),
              tooltip: context.tr('Import list'),
              onPressed: _importList,
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: context.tr('Add a page'),
              onPressed: () => _showEditDialog(null),
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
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
                return IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text(context.tr('Failed to load the useful pages')),
                );
              }
              final bool hideNsfw = context
                  .watch<Settings>()
                  .hideNsfwPublished
                  .value;
              final List<UsefulPage> pages = (snapshot.data ?? const [])
                  .where(
                    (page) =>
                        !hideNsfw ||
                        !(page.nsfw ||
                            ContentMarks.instance.isElementNsfw(
                              'useful:${page.id}',
                            )),
                  )
                  .toList();
              if ((snapshot.data ?? const []).isEmpty) {
                return _emptyState();
              }
              // Open on the shelf that has content until the
              // user picks one (existing rows are Useful Pages).
              final UsefulSectionKind section =
                  !_sectionTouched &&
                      !pages.any((p) => p.sectionKind == _section) &&
                      pages.any((p) => p.sectionKind == UsefulSectionKind.pages)
                  ? UsefulSectionKind.pages
                  : _section;
              final List<UsefulPage> inSection = pages
                  .where((page) => page.sectionKind == section)
                  .toList();
              final List<UsefulPage> visible = inSection
                  .where(
                    (page) =>
                        (_filter == null ||
                            page.effectiveCategory == _filter) &&
                        (section != UsefulSectionKind.pages ||
                            _audience == null ||
                            page.audience == _audience) &&
                        page.matches(_search.text),
                  )
                  .toList();
              final List<String> present = section == UsefulSectionKind.pages
                  ? [
                      // §372: sections exactly as marked, in
                      // snapshot order, even while empty. Tools
                      // lives in Resources, not in this filter.
                      for (final String name in usefulPageSections372)
                        if (name != 'Tools') name,
                      for (final String name
                          in inSection
                              .map((page) => page.effectiveCategory)
                              .toSet())
                        if (!usefulPageSections372.contains(name)) name,
                    ]
                  : (inSection
                        .map((page) => page.effectiveCategory)
                        .toSet()
                        .toList()
                      ..sort());
              // A grid, not a list: one card per page, in the
              // gallery style (like the Custom Templates mosaic).
              return Padding(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CategorySegmentedButton<UsefulSectionKind>(
                      segments: [
                        (
                          value: UsefulSectionKind.sites,
                          label: 'Useful Sites',
                          icon: Icons.language,
                        ),
                        (
                          value: UsefulSectionKind.pages,
                          label: context.tr('Useful Pages'),
                          icon: Icons.bookmark,
                        ),
                      ],
                      selected: section,
                      onChanged: (value) => setState(() {
                        _sectionTouched = true;
                        _section = value;
                        _filter = null;
                        _audience = null;
                      }),
                    ),
                    const SizedBox(height: 8),
                    if (section == UsefulSectionKind.pages) ...[
                      CategorySegmentedButton<UsefulAudience?>(
                        segments: [
                          (
                            value: null,
                            label: context.tr('All'),
                            icon: Icons.select_all,
                          ),
                          (
                            value: UsefulAudience.furry,
                            label: 'Furry',
                            icon: Icons.pets,
                          ),
                          (
                            value: UsefulAudience.brony,
                            label: 'Brony',
                            icon: Icons.auto_awesome,
                          ),
                          (
                            value: UsefulAudience.general,
                            label: 'General',
                            icon: Icons.public,
                          ),
                        ],
                        selected: _audience,
                        onChanged: (value) => setState(() => _audience = value),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        labelText: 'Search useful sites',
                        hintText: context.tr('Title, category, tag…'),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    if (present.isNotEmpty) ...[
                      CategorySegmentedButton<String?>(
                        segments: [
                          (
                            value: null,
                            label: context.tr('All'),
                            icon: Icons.select_all,
                          ),
                          for (final String category in present)
                            (
                              value: category,
                              label: category,
                              icon: Icons.label,
                            ),
                        ],
                        selected: _filter,
                        onChanged: (value) => setState(() => _filter = value),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Expanded(
                      child: visible.isEmpty
                          ? Center(child: Text(context.tr('Nothing matches')))
                          : GridView.builder(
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
            Text(
              context.tr('No useful pages yet'),
              style: TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Save the pages you keep coming back to — a wiki, a reference, a community site — with a title and a category, and open them from here.',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _showEditDialog(null),
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add a page')),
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
                        tooltip: context.tr('Page actions'),
                        onSelected: (String action) async {
                          switch (action) {
                            case 'edit':
                              _showEditDialog(page);
                            case 'nsfw':
                              await ContentMarks.instance.toggleElementNsfw(
                                'useful:${page.id}',
                              );
                            case 'share':
                            case 'export':
                              // §495: the card's favicon and
                              // where the page sits travel
                              // with the document.
                              await Share.chooseDocument(
                                context,
                                export: action == 'export',
                                title: page.title,
                                subtitle: page.exportSubtitle,
                                url: page.url,
                                body: page.description.isEmpty
                                    ? null
                                    : page.description,
                                tags: page.tags,
                                imageUrls: page.exportImages,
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
                          Share.popupMenuItem(context: context),
                          Share.exportPopupMenuItem(context: context),
                          PopupMenuItem(
                            value: 'edit',
                            child: Text(context.tr('Edit')),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(context.tr('Delete')),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Text(
                    page.effectiveCategory == page.audience.label
                        ? '${page.effectiveCategory}'
                              '${page.nsfw ? ' · NSFW' : ''}'
                        : '${page.effectiveCategory} · '
                              '${page.audience.label}'
                              '${page.nsfw ? ' · NSFW' : ''}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (page.tags.isNotEmpty)
                    Text(
                      page.tags.map((t) => '#$t').join(' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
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
  /// §601: a chosen icon (file / URL / post) wins; none
  /// keeps the automatic favicon, preloaded pages included.
  Widget _favicon(UsefulPage page) => page.icon == null
      ? SiteLinkFavicon(url: page.url, size: 64, fallbackSize: 48)
      : SizedBox(
          width: 64,
          height: 64,
          child: CoverImage(
            image: page.icon!,
            interactive: false,
            fit: BoxFit.contain,
          ),
        );

  Future<void> _importList() async {
    await showTask6ImportDialog(
      context,
      title: context.tr('Import useful sites / pages'),
      hint:
          'Paste a JSON list (title/name, url, section: sites, '
          'pages or resources, category/section_name, audience: '
          'furry, brony or general, tags, description, nsfw) or '
          'one site per line: '
          'Title | url | category | tags | description. '
          'Tools rows go to Resources. Re-importing updates '
          'description/tags/NSFW in place — never duplicates.',
      onImport: (text) async {
        final parsed = parseUsefulImport(text);
        final Task6Repository repo = Task6Repository(
          database: context.read<AppStorage>().sqlite,
        );
        final result = await repo.importUsefulPages(parsed.pages);
        final resources = await repo.importResources(parsed.resources);
        UsefulPagesRepository.version.value++;
        return 'Imported ${result.added + resources.added}, '
            'updated ${result.updated + resources.updated}; '
            '${parsed.skipped} skipped (unreadable).';
      },
    );
  }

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
  late final TextEditingController _customCategoryController =
      TextEditingController(text: widget.page?.customCategory);
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.page?.tags ?? const []).join(', '),
  );
  late UsefulPageCategory _category =
      widget.page?.category ?? UsefulPageCategory.other;
  late UsefulSectionKind _sectionKind =
      widget.page?.sectionKind ?? UsefulSectionKind.sites;
  late UsefulAudience _audience =
      widget.page?.audience ?? UsefulAudience.general;
  late final TextEditingController _sectionNameController =
      TextEditingController(
        text: widget.page?.sectionName.isNotEmpty == true
            ? widget.page!.sectionName
            : widget.page?.customCategory,
      );
  String? _error;

  /// §601: custom icon from file, image URL or post link —
  /// the shared cover picker, with preview and Remove.
  /// Removing it returns to the automatic favicon.
  late NoteImage? _icon = widget.page?.icon;
  late bool _nsfw =
      (widget.page?.nsfw ?? false) ||
      (widget.page?.id != null &&
          ContentMarks.instance.isElementNsfw('useful:${widget.page!.id}'));

  @override
  void dispose() {
    _titleController.dispose();
    _urlController.dispose();
    _descriptionController.dispose();
    _customCategoryController.dispose();
    _tagsController.dispose();
    _sectionNameController.dispose();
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
          tags: parseTagList(_tagsController.text),
          customCategory: _customCategoryController.text.trim(),
          sectionKind: _sectionKind,
          sectionName: _sectionNameController.text.trim(),
          audience: _audience,
          nsfw: _nsfw,
          icon: _icon,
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
          tags: parseTagList(_tagsController.text),
          customCategory: _customCategoryController.text.trim(),
          sectionKind: _sectionKind,
          sectionName: _sectionNameController.text.trim(),
          audience: _audience,
          nsfw: _nsfw,
          icon: _icon,
          clearIcon: _icon == null,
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
      content: SingleChildScrollView(
        child: Column(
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
            CoverImageField(
              cover: _icon,
              label: 'Icon',
              onChanged: (icon) => setState(() => _icon = icon),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descriptionController,
              decoration: InputDecoration(
                labelText: 'Description',
                hintText: context.tr('What this page is'),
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
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(value.label),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _category = value);
                }
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _customCategoryController,
              decoration: InputDecoration(
                labelText: 'Your own category (optional)',
                hintText: context.tr('Overrides the category above'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<UsefulSectionKind>(
              initialValue: _sectionKind,
              decoration: const InputDecoration(
                labelText: 'Section',
                border: OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(
                  value: UsefulSectionKind.sites,
                  child: Text('Useful Sites'),
                ),
                DropdownMenuItem(
                  value: UsefulSectionKind.pages,
                  child: Text(context.tr('Useful Pages')),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _sectionKind = value);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sectionNameController,
              decoration: InputDecoration(
                labelText: 'Category / section name',
                hintText: context.tr('Exactly as marked in your list'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<UsefulAudience>(
              initialValue: _audience,
              decoration: const InputDecoration(
                labelText: 'Audience',
                border: OutlineInputBorder(),
              ),
              items: UsefulAudience.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(value.label),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _audience = value);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _tagsController,
              decoration: InputDecoration(
                labelText: 'Tags',
                hintText: context.tr('comma, separated'),
                border: OutlineInputBorder(),
              ),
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
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _save, child: Text(context.tr('Save'))),
      ],
    );
  }
}
