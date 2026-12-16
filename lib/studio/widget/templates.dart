import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// The Custom Templates page (creator mode): the artist's saved
/// commission templates — one reusable price per commission type
/// and medium.
///
/// The list is a mosaic: each template is a card with its first
/// image as the cover (round 24, D5), its name, type and cost.
/// Tap a card for the detail view (images, software, materials)
/// and to start a request or a project from it; the menu edits
/// or deletes it. Add, edit and delete from here; "Use as new
/// Request" opens the work editor pre-filled from the template
/// (type, price, currency, medium, software, materials and the
/// template link), and "Use as new Project" does the same for a
/// project — with the cost as the project's budget instead of a
/// price. The artist sets every cost; no price is hard-coded.
class CustomRequestsPage extends StatefulWidget {
  const CustomRequestsPage({super.key, this.autoAdd = false});

  /// Open the add-template dialog on arrival (Creator Home).
  final bool autoAdd;

  @override
  State<CustomRequestsPage> createState() => _CustomRequestsPageState();
}

class _CustomRequestsPageState extends State<CustomRequestsPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioTemplate>> _templatesFuture = _load();

  Future<List<StudioTemplate>> _load() => _repository.allTemplates();

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editTemplate();
      });
    }
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    // Block body, not `() => _templatesFuture = _load()`: the
    // assignment returns the Future, and setState throws when
    // its callback returns one. This fires from the repository
    // version listener on every template save.
    setState(() {
      _templatesFuture = _load();
    });
  }

  Future<void> _editTemplate([StudioTemplate? template]) async {
    final (List<String> customTypes, List<StudioMaterial> materials) = await (
      _repository.allCustomTypes(),
      _repository.allMaterials(),
    ).wait;
    if (!mounted) return;
    final (StudioTemplate, bool)? result =
        await showDialog<(StudioTemplate, bool)>(
          context: context,
          builder: (context) => _TemplateDialog(
            template: template,
            customTypes: customTypes,
            materials: materials,
            repository: _repository,
          ),
        );
    if (result == null) return;
    final StudioTemplate saved = result.$1;
    // A newly typed "Other" type is saved as a custom type so
    // it shows up in the dropdown afterwards (round 24, D2).
    if (saved.type == StudioTemplateType.other &&
        saved.customType.trim().isNotEmpty) {
      await _repository.insertCustomType(saved.customType.trim());
    }
    if (saved.id == null) {
      final int newId = await _repository.insertTemplate(saved);
      await ContentMarks.instance.setElementNsfw('template:$newId', result.$2);
      if (mounted) {
        await chooseImportFolder(
          context,
          section: 'custom-templates',
          label: context.tr('Custom Templates'),
          itemId: '$newId',
        );
      }
    } else {
      await _repository.updateTemplate(saved);
      if (saved.id != null)
        await ContentMarks.instance.setElementNsfw(
          'template:${saved.id}',
          result.$2,
        );
    }
    _refresh();
  }

  Future<void> _confirmDelete(StudioTemplate template) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${template.name}?'),
        content: Text(
          context.tr(
            'This deletes the template. Works created from it keep their price or budget — only the link is lost.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _repository.deleteTemplate(template.id!);
      _refresh();
    }
  }

  /// Opens the work editor pre-filled from [template]: the
  /// template's name as the title, its type, its cost as the
  /// price (or the budget, for a project), its currency, medium,
  /// software and materials, and the template link kept on the
  /// new work.
  Future<void> _useAsWork(StudioTemplate template, StudioWorkKind kind) async {
    final bool isProject = kind == StudioWorkKind.project;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => WorkEditorPage(
          work: StudioWork(
            title: template.name,
            kind: kind,
            technique: template.medium.label,
            medium: template.medium == StudioTemplateMedium.digital
                ? StudioMedium.digital
                : StudioMedium.traditional,
            price: isProject ? null : template.cost,
            budget: isProject ? template.cost : null,
            currency: template.currency,
            software: template.software,
            softwareCustom: template.softwareCustom,
            requestType: template.displayType,
            materials: template.materials
                .map((material) => material.copyWith())
                .toList(),
            templateId: template.id,
          ),
          allowedKinds: [kind],
        ),
      ),
    );
    _refresh();
  }

  Future<void> _showDetail(StudioTemplate template) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _TemplateDetailDialog(
        template: template,
        repository: _repository,
        onEdit: () => _editTemplate(template),
        onUseAsWork: (StudioWorkKind kind) => _useAsWork(template, kind),
      ),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Custom Templates')),
          actions: [
            SectionFoldersButton(
              section: 'custom-templates',
              label: context.tr('Custom Templates'),
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _editTemplate(),
        tooltip: context.tr('Add template'),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(
            section: 'custom-templates',
            label: context.tr('Custom Templates'),
          ),
          Expanded(
            child: LimitedWidthLayout.builder(
              builder: (context) => ValueListenableBuilder<int>(
                valueListenable: StudioRepository.version,
                builder: (context, _, _) => FutureBuilder<List<StudioTemplate>>(
                  future: _templatesFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: HexagonalLoadingIndicator());
                    }
                    if (snapshot.hasError) {
                      return IconMessage(
                        icon: Icon(Icons.warning_amber),
                        title: Text(context.tr('Failed to load templates')),
                      );
                    }
                    final List<StudioTemplate> templates = snapshot.data ?? [];
                    if (templates.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.request_page, size: 48),
                              const SizedBox(height: 16),
                              Text(
                                context.tr('No custom requests yet'),
                                style: Theme.of(context).textTheme.titleLarge,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                context.tr(
                                  'Save a price for each kind of commission you offer, then start a new request or project from it in one tap.',
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                onPressed: () => _editTemplate(),
                                icon: const Icon(Icons.add),
                                label: Text(context.tr('Add one')),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    // A mosaic, not a list: the template's first image
                    // is the card's cover (round 24, D5).
                    return GridView.builder(
                      padding: LimitedWidthLayout.of(
                        context,
                      ).padding.add(defaultActionListPadding),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 0.75,
                          ),
                      itemCount: templates.length,
                      itemBuilder: (context, index) =>
                          _templateCard(templates[index]),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _templateCard(StudioTemplate template) {
    final CharacterImage? image = template.mainImage;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showDetail(template),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: image == null
                  ? ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: const Icon(Icons.request_page, size: 48),
                    )
                  : TemplateImageView(image: image, repository: _repository),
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
                          template.name,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: context.tr('Template actions'),
                        onSelected: (String action) async {
                          switch (action) {
                            case 'folder':
                              if (template.id != null) {
                                await moveSectionItemToFolder(
                                  context,
                                  section: 'custom-templates',
                                  label: context.tr('Templates'),
                                  itemId: '${template.id}',
                                );
                              }
                            case 'unfolder':
                              if (template.id != null) {
                                await removeSectionItemFromFolder(
                                  section: 'custom-templates',
                                  itemId: '${template.id}',
                                );
                              }
                            case 'edit':
                              _editTemplate(template);
                            case 'nsfw':
                              ContentMarks.instance.toggleElementNsfw(
                                'template:${template.id}',
                              );
                            case 'share':
                            case 'export':
                              // §495: local reference images
                              // resolve to their real file so
                              // PDF/EPUB embed them (the stored
                              // name alone never resolves).
                              final List<String> templateImages = [
                                for (final image in template.images)
                                  if (image.path.isNotEmpty)
                                    image.isLocal
                                        ? (await _repository.localTemplateFile(
                                                image.path,
                                              ))?.path ??
                                              image.path
                                        : image.path,
                              ];
                              if (!context.mounted) return;
                              await Share.chooseDocument(
                                context,
                                export: action == 'export',
                                title: template.name,
                                subtitle: template.displayType,
                                body: [
                                  'Cost: ${formatCurrencyAmount(template.cost, template.currency.code)}',
                                  'Medium: ${template.medium.label}',
                                  if (template.displaySoftware.isNotEmpty)
                                    'Software: ${template.displaySoftware}',
                                  if (template.materials.isNotEmpty)
                                    '## Materials\n${[for (final material in template.materials) '- ${material.label}: ${formatCurrencyAmount(material.price, material.currency.code)}${material.includePrice ? '' : ' (not included in cost)'}'].join('\n')}',
                                ].join('\n\n'),
                                imageUrls: templateImages,
                              );
                            case 'delete':
                              _confirmDelete(template);
                            case 'request':
                              _useAsWork(template, StudioWorkKind.request);
                            case 'project':
                              _useAsWork(template, StudioWorkKind.project);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'folder',
                            child: Text(context.tr('Move to…')),
                          ),
                          PopupMenuItem(
                            value: 'unfolder',
                            child: Text(context.tr('Remove from folder')),
                          ),
                          PopupMenuItem(
                            value: 'nsfw',
                            child: Text(
                              ContentMarks.instance.isElementNsfw(
                                    'template:${template.id}',
                                  )
                                  ? 'Unmark NSFW'
                                  : 'Mark NSFW',
                            ),
                          ),
                          PopupMenuItem(
                            value: 'request',
                            child: Text(context.tr('Use as new Request')),
                          ),
                          PopupMenuItem(
                            value: 'project',
                            child: Text(context.tr('Use as new Project')),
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
                    template.displayType,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatCurrencyAmount(template.cost, template.currency.code),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The detail view of one template: all its images, its type,
/// cost and currency, medium, software and materials, with the
/// actions to start a request or a project from it.
/// Opens a template's detail dialog (§149): folder and
/// selection tiles open the same detail as the Templates
/// page; Edit / New Request / New Project only appear when
/// the caller wires them (the Templates page does).
Future<void> showStudioTemplateDetail(
  BuildContext context, {
  required StudioTemplate template,
  required StudioRepository repository,
  VoidCallback? onEdit,
  void Function(StudioWorkKind kind)? onUseAsWork,
}) => showDialog<void>(
  context: context,
  builder: (context) => _TemplateDetailDialog(
    template: template,
    repository: repository,
    onEdit: onEdit,
    onUseAsWork: onUseAsWork,
  ),
);

class _TemplateDetailDialog extends StatelessWidget {
  const _TemplateDetailDialog({
    required this.template,
    required this.repository,
    this.onEdit,
    this.onUseAsWork,
  });

  final StudioTemplate template;

  final StudioRepository repository;

  final VoidCallback? onEdit;

  final void Function(StudioWorkKind kind)? onUseAsWork;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(template.name),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (template.images.isNotEmpty) ...[
                SizedBox(
                  height: 180,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: template.images.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: TemplateImageView(
                          image: template.images[index],
                          repository: repository,
                          width: 180,
                          height: 180,
                          interactive: true,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              _row('Type', template.displayType),
              _row(
                'Cost',
                formatCurrencyAmount(template.cost, template.currency.code),
              ),
              _row('Medium', template.medium.label),
              if (template.displaySoftware.isNotEmpty)
                _row('Software', template.displaySoftware),
              if (template.materials.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  context.tr('Materials'),
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                for (final WorkMaterial material in template.materials)
                  ListTile(
                    leading: const Icon(Icons.inventory_2),
                    title: Text(material.label),
                    subtitle: Text(
                      material.includePrice
                          ? 'Included in the price'
                          : 'Not charged to the client',
                    ),
                    trailing: Text(
                      formatCurrencyAmount(
                        material.price,
                        material.currency.code,
                      ),
                    ),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (onEdit != null)
          TextButton(onPressed: onEdit, child: Text(context.tr('Edit'))),
        if (onUseAsWork != null) ...[
          FilledButton.tonalIcon(
            onPressed: () {
              Navigator.of(context).pop();
              onUseAsWork!(StudioWorkKind.request);
            },
            icon: const Icon(Icons.markunread_mailbox),
            label: Text(context.tr('New Request')),
          ),
          FilledButton.tonalIcon(
            onPressed: () {
              Navigator.of(context).pop();
              onUseAsWork!(StudioWorkKind.project);
            },
            icon: const Icon(Icons.folder),
            label: Text(context.tr('New Project')),
          ),
        ],
      ],
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        Text(value),
      ],
    ),
  );
}

/// Add/edit dialog for one template: name, commission type
/// (built-in, a saved custom type, or "Other" with a typed name
/// that is saved as a new custom type), cost and currency,
/// medium, software for digital work, images, and materials for
/// traditional work. The cost is the artist's own price — the
/// field starts at 0 and is never pre-filled from anywhere else.
class _TemplateDialog extends StatefulWidget {
  const _TemplateDialog({
    this.template,
    required this.customTypes,
    required this.materials,
    required this.repository,
  });

  final StudioTemplate? template;

  final List<String> customTypes;

  final List<StudioMaterial> materials;

  final StudioRepository repository;

  @override
  State<_TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends State<_TemplateDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.template?.name ?? '',
  );
  late final TextEditingController _costController = TextEditingController(
    text: widget.template == null
        ? ''
        : widget.template!.cost.toStringAsFixed(2),
  );
  late final TextEditingController _customTypeController =
      TextEditingController(text: widget.template?.customType ?? '');
  late final TextEditingController _softwareCustomController =
      TextEditingController(text: widget.template?.softwareCustom ?? '');
  late final TextEditingController _urlController = TextEditingController();

  late String? _typeChoice = _initialTypeChoice(widget.template);
  late StudioTemplateMedium _medium =
      widget.template?.medium ?? StudioTemplateMedium.digital;
  late StudioCurrency _currency =
      widget.template?.currency ?? StudioCurrency.mxn;
  late StudioSoftware? _software = widget.template?.software;
  late List<CharacterImage> _images = List<CharacterImage>.of(
    widget.template?.images ?? [],
  );
  late List<WorkMaterial> _materials = List<WorkMaterial>.of(
    widget.template?.materials ?? [],
  );

  bool _busy = false;
  late bool _nsfw =
      widget.template?.id != null &&
      ContentMarks.instance.isElementNsfw('template:${widget.template!.id}');
  String? _error;

  /// The type dropdown's value: the built-in type's name, or
  /// 'custom' when the template carries a custom type (built-in
  /// labels and saved custom types are offered as items too).
  static String? _initialTypeChoice(StudioTemplate? template) {
    if (template == null) return StudioTemplateType.iconHeadshot.name;
    if (template.type == StudioTemplateType.other) return 'custom';
    return template.type.name;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _costController.dispose();
    _customTypeController.dispose();
    _softwareCustomController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick an image for this template',
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        // On Android the picker can return a content URI it cannot
        // resolve to a path (PlatformFile.path == null, e.g. picking
        // from Google Photos): withData keeps the bytes so the file
        // still saves instead of being silently dropped.
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not pick a file: $e');
      return;
    }
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final PlatformFile file = picked.first;
      final String stored;
      if (file.path != null) {
        stored = await widget.repository.storeLocalTemplateFile(
          File(file.path!),
          file.name,
        );
      } else if (file.bytes != null) {
        stored = await widget.repository.storeLocalTemplateBytes(
          file.bytes!,
          file.name,
        );
      } else {
        throw Exception('the picked file has no readable data');
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _images = [..._images, CharacterImage.local(stored)];
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not save that image ($e). Try another file.';
      });
    }
  }

  Future<void> _addUrl() async {
    final String url = _urlController.text.trim();
    if (url.isEmpty || _busy) return;
    // A direct image link keeps the current behavior: stored
    // as-is, no fetch, no busy state.
    if (isDirectImageUrl(url)) {
      setState(() {
        _images = [..._images, CharacterImage.url(url)];
        _urlController.clear();
        _error = null;
      });
      return;
    }
    // A post link resolves to the post first: the stored URL is
    // the post's sample (mosaic cover), not the post page — an
    // HTML page can never render as an image. Anything else is
    // an error in the dialog, never a tile that cannot load.
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String stored = await templateImageUrlForPaste(
        url,
        furAffinityCookie: await _faCookie(),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _images = [..._images, CharacterImage.url(stored)];
        _urlController.clear();
      });
    } on TemplateImageUrlException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not add that image ($e).';
      });
    }
  }

  /// The stored FurAffinity session cookies, for the post-link
  /// resolutions that need them (see [furAffinitySessionCookie]).
  Future<String?> _faCookie() async {
    try {
      return await furAffinitySessionCookie(context);
    } on Object {
      return null;
    }
  }

  void _save() {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the template a name.');
      return;
    }
    final double? cost = double.tryParse(
      _costController.text.trim().replaceAll(',', '.'),
    );
    if (cost == null || cost < 0) {
      setState(() => _error = 'The cost must be a number (0 or more).');
      return;
    }
    final bool isCustom = _typeChoice == 'custom';
    final bool isOther = _typeChoice == StudioTemplateType.other.name;
    final String customType = isCustom
        ? _customTypeController.text.trim()
        : isOther
        ? _customTypeController.text.trim()
        : '';
    if ((isCustom || isOther) && customType.isEmpty) {
      setState(() => _error = 'Type the custom type name.');
      return;
    }
    final StudioTemplateType type = isCustom
        ? StudioTemplateType.other
        : StudioTemplateType.fromName(_typeChoice);
    Navigator.of(context).pop((
      StudioTemplate(
        id: widget.template?.id,
        name: name,
        type: type,
        customType: customType,
        cost: cost,
        currency: _currency,
        medium: _medium,
        software: _medium == StudioTemplateMedium.digital ? _software : null,
        softwareCustom: _medium == StudioTemplateMedium.digital
            ? _softwareCustomController.text.trim()
            : '',
        images: _images,
        materials: _medium == StudioTemplateMedium.traditional
            ? _materials
            : const [],
        createdAt: widget.template?.createdAt,
        updatedAt: widget.template?.updatedAt,
      ),
      _nsfw,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.template == null ? 'New template' : 'Edit template'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: 'Name *',
                  hintText: context.tr('e.g. Fullbody digital'),
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _typeChoice,
                decoration: const InputDecoration(
                  labelText: 'Type',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final StudioTemplateType type
                      in StudioTemplateType.values)
                    DropdownMenuItem(value: type.name, child: Text(type.label)),
                  for (final String custom in widget.customTypes)
                    DropdownMenuItem(
                      value: 'custom:$custom',
                      child: Text(custom),
                    ),
                ],
                onChanged: (String? value) => setState(() {
                  if (value != null && value.startsWith('custom:')) {
                    _typeChoice = 'custom';
                    _customTypeController.text = value.substring(
                      'custom:'.length,
                    );
                  } else {
                    _typeChoice = value;
                  }
                }),
              ),
              if (_typeChoice == 'custom' ||
                  _typeChoice == StudioTemplateType.other.name) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customTypeController,
                  decoration: InputDecoration(
                    labelText: 'Custom type *',
                    hintText: context.tr('e.g. Animated YCH'),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
                Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    context.tr(
                      'Saved as a new type — it will show up in this dropdown afterwards.',
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _costController,
                      decoration: InputDecoration(
                        labelText: 'Cost',
                        hintText: context.tr('Your price for this commission'),
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 130,
                    child: DropdownButtonFormField<StudioCurrency>(
                      initialValue: _currency,
                      // The box is fixed-width and the selected
                      // label ('$ MXN') is wider than the button
                      // row without this: it overflows instead of
                      // ellipsizing (same fix as the material and
                      // work currency pickers).
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Currency',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final StudioCurrency currency
                            in StudioCurrency.values)
                          DropdownMenuItem(
                            value: currency,
                            child: Text(currency.displayLabel),
                          ),
                      ],
                      onChanged: (StudioCurrency? value) => setState(
                        () => _currency = value ?? StudioCurrency.mxn,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Medium'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              SegmentedButton<StudioTemplateMedium>(
                segments: [
                  for (final StudioTemplateMedium medium
                      in StudioTemplateMedium.values)
                    ButtonSegment(value: medium, label: Text(medium.label)),
                ],
                selected: {_medium},
                onSelectionChanged: (Set<StudioTemplateMedium> value) =>
                    setState(() => _medium = value.single),
              ),
              if (_medium == StudioTemplateMedium.digital) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<StudioSoftware>(
                  initialValue: _software,
                  decoration: InputDecoration(
                    labelText: 'Software',
                    hintText: context.tr('What you draw in (digital work)'),
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final StudioSoftware software in StudioSoftware.values)
                      DropdownMenuItem(
                        value: software,
                        child: Text(software.label),
                      ),
                  ],
                  onChanged: (StudioSoftware? value) =>
                      setState(() => _software = value),
                ),
                if (_software == StudioSoftware.other) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _softwareCustomController,
                    decoration: const InputDecoration(
                      labelText: 'Custom software',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 16),
              Text(
                context.tr('Images'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                context.tr(
                  'Visual references for this template — the first one is the cover in the mosaic.',
                ),
              ),
              const SizedBox(height: 8),
              // Attached images in a grid, never a list: the
              // image itself, a delete button on top, and the
              // file name below (see [StudioEditorImageTile]).
              if (_images.isNotEmpty)
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.8,
                  ),
                  itemCount: _images.length,
                  itemBuilder: (context, i) => StudioEditorImageTile(
                    image: TemplateImageView(
                      image: _images[i],
                      repository: widget.repository,
                      interactive: true,
                    ),
                    fileName: studioEditorImageDisplayName(_images[i]),
                    onDelete: () => setState(
                      () =>
                          _images = List<CharacterImage>.of(_images)
                            ..removeAt(i),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _urlController,
                      decoration: const InputDecoration(
                        labelText: 'Image URL',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.url,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _addUrl,
                    child: Text(context.tr('Add')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _pickFile,
                icon: const Icon(Icons.file_open),
                label: Text(context.tr('Pick a file')),
              ),
              if (_busy) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              if (_medium == StudioTemplateMedium.traditional) ...[
                const SizedBox(height: 16),
                WorkMaterialsPicker(
                  materials: widget.materials,
                  selected: _materials,
                  onChanged: (List<WorkMaterial> value) =>
                      setState(() => _materials = value),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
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
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _save, child: Text(context.tr('Save'))),
      ],
    );
  }
}
