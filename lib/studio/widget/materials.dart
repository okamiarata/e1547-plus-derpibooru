import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// The image extensions the studio image pickers accept. A
/// [FileType.custom] pick with these extensions opens the
/// system Files UI (`ACTION_OPEN_DOCUMENT`) on Android, while
/// [FileType.image] fires the Gallery app (`ACTION_PICK`) —
/// whose round-trip fails on some phones: the chooser opens,
/// a file is chosen, and nothing arrives in the app. Every
/// studio image picker routes through this list (see
/// [FilePicker] call sites in notes, block_editor, editor,
/// contact_editor, published, templates, materials and
/// manual_editor).
const List<String> studioImagePickerExtensions = [
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'heic',
  'heif',
];

/// The Materials page (round 24, E): the artist's library of
/// physical materials — what it is, where to buy it, what it
/// costs and how much is left.
///
/// The list exists first of all for stock control and for
/// knowing what each commission needs; the price is secondary.
/// Grouped and filtered by provider and by user-created
/// category, searchable by name, tags, category or provider.
/// Tap a material to edit it; the + button adds one. Materials
/// picked here are the ones a traditional Custom Template can
/// list (see [WorkMaterialsPicker]).
class MaterialsPage extends StatefulWidget {
  const MaterialsPage({
    super.key,
    this.initialProviderContactId,
    this.initialProviderName,
    this.autoAdd = false,
  });

  /// When the page was opened from a provider contact, new
  /// materials created here are linked to that provider (see
  /// [showMaterialEditDialog]).
  final int? initialProviderContactId;

  /// The provider contact's name, shown on the new material.
  final String? initialProviderName;

  /// Open the add-material dialog on arrival (Creator Home).
  final bool autoAdd;

  @override
  State<MaterialsPage> createState() => _MaterialsPageState();
}

class _MaterialsPageState extends State<MaterialsPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioMaterial>> _materialsFuture = _loadMaterials();
  late Future<List<String>> _categoriesFuture = _loadCategories();

  final TextEditingController _searchController = TextEditingController();

  String _query = '';
  String? _providerFilter;
  String? _categoryFilter;

  Future<List<StudioMaterial>> _loadMaterials() => _repository.allMaterials();

  Future<List<String>> _loadCategories() => _repository.allMaterialCategories();

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editMaterial();
      });
    }
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _materialsFuture = _loadMaterials();
      _categoriesFuture = _loadCategories();
    });
  }

  List<StudioMaterial> _filtered(List<StudioMaterial> materials) {
    return materials.where((material) {
      if (_providerFilter != null && material.provider != _providerFilter) {
        return false;
      }
      if (_categoryFilter != null) {
        if (_categoryFilter == '') {
          if (material.category.isNotEmpty) return false;
        } else if (material.category != _categoryFilter) {
          return false;
        }
      }
      return materialMatchesQuery(material, _query);
    }).toList();
  }

  Future<void> _editMaterial([StudioMaterial? material]) async {
    final StudioMaterial? saved = await showMaterialEditDialog(
      context,
      material: material,
      initialProviderContactId: widget.initialProviderContactId,
      initialProviderName: widget.initialProviderName,
    );
    if (saved != null) _refresh();
  }

  Future<void> _confirmDelete(StudioMaterial material) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${material.name}?'),
        content: Text(
          context.tr(
            'This deletes the material from the library. Requests that already list it keep their snapshot — only the library entry is gone.',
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
      await _repository.deleteMaterial(material.id!);
      _refresh();
    }
  }

  Future<void> _manageCategories() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _CategoriesDialog(repository: _repository),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Materials / Shop Lists')),
          actions: [
            SectionFoldersButton(
              section: 'materials',
              label: context.tr('Materials'),
            ),
            IconButton(
              icon: const Icon(Icons.shopping_cart_outlined),
              tooltip: context.tr('Shop Lists'),
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ShopListsPage())),
            ),
            IconButton(
              icon: const Icon(Icons.receipt_long_outlined),
              tooltip: context.tr('Purchase history'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const PurchaseHistoryPage(scope: 'materials'),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.category),
              tooltip: context.tr('Manage categories'),
              onPressed: _manageCategories,
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _editMaterial(),
        tooltip: context.tr('Add material'),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(
            section: 'materials',
            label: context.tr('Materials'),
          ),
          Expanded(
            child: LimitedWidthLayout.builder(
              builder: (context) => Column(
                children: [
                  Padding(
                    padding: LimitedWidthLayout.of(
                      context,
                    ).padding.add(defaultActionListPadding),
                    child: Column(
                      children: [
                        TextField(
                          controller: _searchController,
                          decoration: InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: context.tr(
                              'Search name, tags, category or provider',
                            ),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (value) => setState(() => _query = value),
                        ),
                        const SizedBox(height: 8),
                        FutureBuilder<List<StudioMaterial>>(
                          future: _materialsFuture,
                          builder: (context, snapshot) {
                            final List<StudioMaterial> materials =
                                snapshot.data ?? [];
                            final List<String> providers = {
                              for (final StudioMaterial material in materials)
                                if (material.provider.isNotEmpty)
                                  material.provider,
                            }.toList()..sort();
                            return HorizontalWheelScrollView(
                              child: Row(
                                children: [
                                  ChoiceChip(
                                    label: Text(context.tr('All providers')),
                                    selected: _providerFilter == null,
                                    onSelected: (_) =>
                                        setState(() => _providerFilter = null),
                                  ),
                                  for (final String provider in providers) ...[
                                    const SizedBox(width: 8),
                                    ChoiceChip(
                                      label: Text(provider),
                                      selected: _providerFilter == provider,
                                      onSelected: (_) => setState(
                                        () => _providerFilter = provider,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        FutureBuilder<List<String>>(
                          future: _categoriesFuture,
                          builder: (context, snapshot) {
                            final List<String> categories = snapshot.data ?? [];
                            return CategorySegmentedButton<String?>(
                              segments: [
                                (
                                  value: null,
                                  label: context.tr('All categories'),
                                  icon: Icons.select_all,
                                ),
                                (
                                  value: '',
                                  label: context.tr('Uncategorized'),
                                  icon: Icons.label_off_outlined,
                                ),
                                for (final String category in categories)
                                  (
                                    value: category,
                                    label: category,
                                    icon: Icons.category_outlined,
                                  ),
                              ],
                              selected: _categoryFilter,
                              onChanged: (value) =>
                                  setState(() => _categoryFilter = value),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ValueListenableBuilder<int>(
                      valueListenable: StudioRepository.version,
                      builder: (context, _, _) => FutureBuilder<List<StudioMaterial>>(
                        future: _materialsFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Center(
                              child: HexagonalLoadingIndicator(),
                            );
                          }
                          if (snapshot.hasError) {
                            return IconMessage(
                              icon: Icon(Icons.warning_amber),
                              title: Text(
                                context.tr('Failed to load materials'),
                              ),
                            );
                          }
                          final List<StudioMaterial> materials = _filtered(
                            snapshot.data ?? [],
                          );
                          if (materials.isEmpty) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(32),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.inventory_2, size: 48),
                                    const SizedBox(height: 16),
                                    Text(
                                      (snapshot.data ?? []).isEmpty
                                          ? 'No materials yet'
                                          : 'No materials match',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      (snapshot.data ?? []).isEmpty
                                          ? 'Keep track of what you have, where '
                                                'to buy more, and what each '
                                                'commission needs.'
                                          : 'Try a different search or filter.',
                                      textAlign: TextAlign.center,
                                    ),
                                    if ((snapshot.data ?? []).isEmpty) ...[
                                      const SizedBox(height: 16),
                                      FilledButton.icon(
                                        onPressed: () => _editMaterial(),
                                        icon: const Icon(Icons.add),
                                        label: Text(context.tr('Add one')),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }
                          // §495: materials in a post-style
                          // grid, never a list.
                          return GridView.builder(
                            padding: LimitedWidthLayout.of(
                              context,
                            ).padding.add(defaultActionListPadding),
                            gridDelegate: customGridDelegate(context),
                            itemCount: materials.length,
                            itemBuilder: (context, index) =>
                                _materialTile(materials[index]),
                          );
                        },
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

  Widget _materialTile(StudioMaterial material) {
    final CharacterImage? image = material.mainImage;
    // §495: post-style grid tile — image fills the tile,
    // title/price strip below, menu over the image.
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _editMaterial(material),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  image == null
                      ? ColoredBox(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.inventory_2, size: 40),
                        )
                      : MaterialImageView(
                          image: image,
                          repository: _repository,
                        ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Material(
                      type: MaterialType.transparency,
                      child: PopupMenuButton<String>(
                        tooltip: context.tr('Material actions'),
                        onSelected: (String action) async {
                          switch (action) {
                            case 'folder':
                              if (material.id != null) {
                                await moveSectionItemToFolder(
                                  context,
                                  section: 'materials',
                                  label: context.tr('Materials'),
                                  itemId: '${material.id}',
                                );
                              }
                            case 'unfolder':
                              if (material.id != null) {
                                await removeSectionItemFromFolder(
                                  section: 'materials',
                                  itemId: '${material.id}',
                                );
                              }
                            case 'history':
                              // §202: record the purchase, then rank it
                              // and add a note in the history.
                              await _repository.recordPurchase(
                                PurchaseHistoryEntry(
                                  scope: 'materials',
                                  kind: material.category.isEmpty
                                      ? 'Material'
                                      : material.category,
                                  sourceKind: 'material',
                                  sourceId: material.id,
                                  name: material.name,
                                  provider: material.provider,
                                  price: material.price,
                                  currency: material.currency.code,
                                ),
                              );
                              if (mounted) {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const PurchaseHistoryPage(
                                      scope: 'materials',
                                    ),
                                  ),
                                );
                              }
                            case 'offers':
                              if (material.id != null)
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        MaterialOffersPage(material: material),
                                  ),
                                );
                            case 'edit':
                              _editMaterial(material);
                            case 'nsfw':
                              ContentMarks.instance.toggleElementNsfw(
                                'material:${material.id}',
                              );
                            case 'share':
                            case 'export':
                              // §495: local images resolve to their
                              // real file so PDF/EPUB embed them.
                              final List<String> materialImages = [
                                for (final image in material.images)
                                  if (image.path.isNotEmpty)
                                    image.isLocal
                                        ? (await _repository.localMaterialFile(
                                                image.path,
                                              ))?.path ??
                                              image.path
                                        : image.path,
                              ];
                              if (!context.mounted) return;
                              await Share.chooseDocument(
                                context,
                                export: action == 'export',
                                title: material.name,
                                url: material.link.isEmpty
                                    ? null
                                    : material.link,
                                subtitle: [
                                  if (material.category.isNotEmpty)
                                    material.category,
                                  if (material.provider.isNotEmpty)
                                    material.provider,
                                ].join(' · '),
                                body: [
                                  'Price: ${formatCurrencyAmount(material.price, material.currency.code)}',
                                  'Stock: ${material.stock}',
                                  if (material.category.isNotEmpty)
                                    'Category: ${material.category}',
                                  if (material.provider.isNotEmpty)
                                    'Provider: ${material.provider}',
                                  if (material.contact.isNotEmpty)
                                    'Contact: ${material.contact}',
                                ].join('\n'),
                                tags: material.tags,
                                imageUrls: materialImages,
                              );
                            case 'delete':
                              _confirmDelete(material);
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
                                    'material:${material.id}',
                                  )
                                  ? 'Unmark NSFW'
                                  : 'Mark NSFW',
                            ),
                          ),
                          PopupMenuItem(
                            value: 'offers',
                            child: Text(context.tr('Providers / offers')),
                          ),
                          PopupMenuItem(
                            value: 'history',
                            child: Text(context.tr('Rate purchase')),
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
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    material.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [
                      if (material.category.isNotEmpty) material.category,
                      if (material.provider.isNotEmpty) material.provider,
                      if (material.stock <= 0)
                        'Out of stock'
                      else
                        'Stock: ${material.stock}',
                      formatCurrencyAmount(
                        material.price,
                        material.currency.code,
                      ),
                    ].join(' • '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: dimTextColor(context),
                    ),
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

/// Shows one material image: a local file from the materials
/// folder, or a remote image through the app's image cache — the
/// same pattern as characters (`CharacterImageView`).
class MaterialImageView extends StatelessWidget {
  const MaterialImageView({
    super.key,
    required this.image,
    required this.repository,
    this.height,
    this.width,
    this.fit = BoxFit.cover,
    this.interactive = false,
  });

  final CharacterImage image;

  final StudioRepository repository;

  final double? height;

  final double? width;

  final BoxFit fit;

  final bool interactive;

  @override
  Widget build(BuildContext context) {
    if (image.isLocal) {
      return FutureBuilder<File?>(
        future: repository.localMaterialFile(image.path),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) return _placeholder(context);
          final Widget view = Image.file(
            file,
            height: height,
            width: width,
            fit: fit,
          );
          if (!interactive) return view;
          return InkWell(
            onTap: () => openMediaViewer(
              context,
              file: file,
              title: context.tr('Image'),
            ),
            child: view,
          );
        },
      );
    }
    final Widget view = CachedNetworkImage(
      imageUrl: image.path,
      httpHeaders: mediaHttpHeaders(image.path),
      height: height,
      width: width,
      fit: fit,
      placeholder: (context, url) => _placeholder(context),
      errorWidget: (context, url, error) => _placeholder(context),
    );
    if (!interactive) return view;
    return InkWell(
      onTap: () => openMediaViewer(
        context,
        imageUrl: image.path,
        title: context.tr('Image'),
      ),
      child: view,
    );
  }

  Widget _placeholder(BuildContext context) => Container(
    height: height,
    width: width,
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: const Icon(Icons.image_outlined, size: 32),
  );
}

/// Shows one template image: a local file from the templates
/// folder, or a remote image — the same pattern as
/// [MaterialImageView].
class TemplateImageView extends StatelessWidget {
  const TemplateImageView({
    super.key,
    required this.image,
    required this.repository,
    this.height,
    this.width,
    this.fit = BoxFit.cover,
    this.interactive = false,
  });

  final CharacterImage image;

  final StudioRepository repository;

  final double? height;

  final double? width;

  final BoxFit fit;

  final bool interactive;

  @override
  Widget build(BuildContext context) {
    if (image.isLocal) {
      return FutureBuilder<File?>(
        future: repository.localTemplateFile(image.path),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) return _placeholder(context);
          final Widget view = Image.file(
            file,
            height: height,
            width: width,
            fit: fit,
          );
          if (!interactive) return view;
          return InkWell(
            onTap: () => openMediaViewer(
              context,
              file: file,
              title: context.tr('Image'),
            ),
            child: view,
          );
        },
      );
    }
    final Widget view = CachedNetworkImage(
      imageUrl: image.path,
      httpHeaders: mediaHttpHeaders(image.path),
      height: height,
      width: width,
      fit: fit,
      placeholder: (context, url) => _placeholder(context),
      errorWidget: (context, url, error) => _placeholder(context),
    );
    if (!interactive) return view;
    return InkWell(
      onTap: () => openMediaViewer(
        context,
        imageUrl: image.path,
        title: context.tr('Image'),
      ),
      child: view,
    );
  }

  Widget _placeholder(BuildContext context) => Container(
    height: height,
    width: width,
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: const Icon(Icons.image_outlined, size: 32),
  );
}

/// The name a stored local file shows as in an editor: the
/// store prefixes every file with its save timestamp
/// (`<microseconds>_<original name>`), which is an
/// implementation detail — the user picked the original name.
String studioStoredFileDisplayName(String storedName) =>
    storedName.replaceFirst(RegExp(r'^\d+_'), '');

/// The name one attached image shows under its tile: a local
/// file's stored name without its timestamp prefix, or a remote
/// image's last URL segment.
String studioEditorImageDisplayName(CharacterImage image) {
  if (image.isLocal) return studioStoredFileDisplayName(image.path);
  final List<String> segments = Uri.tryParse(image.path)?.pathSegments ?? [];
  return segments.isEmpty ? image.path : segments.last;
}

/// One attached image in an editor dialog: the image itself in
/// a grid tile, a delete button on top, and the file name below
/// — the grid-preview pattern every editor's pending/attached
/// files use (images in a grid, never a list row; see the
/// References grid). [image] is the already-resolved image
/// widget (e.g. [MaterialImageView]); the tile only frames it.
class StudioEditorImageTile extends StatelessWidget {
  const StudioEditorImageTile({
    super.key,
    required this.image,
    required this.fileName,
    required this.onDelete,
    this.onTap,
  });

  final Widget image;

  final String fileName;

  final VoidCallback onDelete;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(onTap: onTap, child: image),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: InkWell(
                  onTap: onDelete,
                  child: const CircleAvatar(
                    radius: 10,
                    child: Icon(Icons.close, size: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Picks the materials of one template or request from the
/// library (round 24, D6/E): each picked material keeps a
/// checkbox for whether its price counts towards the
/// commission's cost (on by default — see [WorkMaterial]).
class WorkMaterialsPicker extends StatelessWidget {
  const WorkMaterialsPicker({
    super.key,
    required this.materials,
    required this.selected,
    required this.onChanged,
  });

  final List<StudioMaterial> materials;

  final List<WorkMaterial> selected;

  final void Function(List<WorkMaterial> selected) onChanged;

  @override
  Widget build(BuildContext context) {
    if (materials.isEmpty) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.inventory_2),
          title: Text(context.tr('No materials in the library yet')),
          subtitle: Text(
            context.tr(
              'Add materials from the Materials page first, then pick them here.',
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('Materials (traditional work)'),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          context.tr(
            'The list is for stock control and knowing what the commission needs — a material is charged by default, untick it to leave its price out.',
          ),
        ),
        const SizedBox(height: 8),
        for (final StudioMaterial material in materials)
          _pickerRow(context, material),
      ],
    );
  }

  Widget _pickerRow(BuildContext context, StudioMaterial material) {
    final int index = selected.indexWhere(
      (entry) => entry.materialId == material.id,
    );
    final bool picked = index >= 0;
    final WorkMaterial? entry = picked ? selected[index] : null;
    return Card(
      child: Column(
        children: [
          CheckboxListTile(
            title: Text(material.name),
            subtitle: Text(
              [
                if (material.category.isNotEmpty) material.category,
                formatCurrencyAmount(material.price, material.currency.code),
                if (material.stock <= 0) 'Out of stock',
              ].join(' • '),
            ),
            value: picked,
            onChanged: (bool? value) {
              final List<WorkMaterial> next = List<WorkMaterial>.of(selected);
              if (value ?? false) {
                next.add(WorkMaterial.fromMaterial(material));
              } else {
                next.removeAt(index);
              }
              onChanged(next);
            },
            controlAffinity: ListTileControlAffinity.leading,
          ),
          if (picked)
            CheckboxListTile(
              title: Text(context.tr('Include its price in the cost')),
              value: entry!.includePrice,
              dense: true,
              onChanged: (bool? value) {
                final List<WorkMaterial> next = List<WorkMaterial>.of(selected);
                next[index] = entry.copyWith(includePrice: value ?? true);
                onChanged(next);
              },
              controlAffinity: ListTileControlAffinity.leading,
            ),
        ],
      ),
    );
  }
}

/// Opens the add/edit dialog for one material and saves the
/// result (insert when new, update when editing), returning the
/// saved material or null when cancelled. The provider contact
/// ([initialProviderContactId] / [initialProviderName]) pre-links
/// a new material to that provider — the "+" on a provider
/// contact's detail page opens the creator this way, so the
/// material shows on the contact without extra steps. Editing a
/// material keeps its own provider link; the initial one only
/// applies when the material has none yet.
Future<StudioMaterial?> showMaterialEditDialog(
  BuildContext context, {
  StudioMaterial? material,
  int? initialProviderContactId,
  String? initialProviderName,
  String? initialLink,
}) async {
  material ??= initialLink == null
      ? null
      : StudioMaterial(name: '', link: initialLink);
  final StudioRepository repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final List<String> categories = await repository.allMaterialCategories();
  if (!context.mounted) return null;
  final (StudioMaterial, bool)? result =
      await showDialog<(StudioMaterial, bool)>(
        context: context,
        builder: (context) => _MaterialDialog(
          material: material,
          categories: categories,
          repository: repository,
          initialProviderContactId: initialProviderContactId,
          initialProviderName: initialProviderName,
        ),
      );
  if (result == null) return null;
  final StudioMaterial saved = result.$1;
  if (saved.id == null) {
    final int id = await repository.insertMaterial(saved);
    if (context.mounted) {
      await chooseImportFolder(
        context,
        section: 'materials',
        label: context.tr('Materials'),
        itemId: '$id',
      );
    }
    await ContentMarks.instance.setElementNsfw('material:$id', result.$2);
    return saved.copyWith(id: id);
  }
  await repository.updateMaterial(saved);
  if (saved.id != null)
    await ContentMarks.instance.setElementNsfw(
      'material:${saved.id}',
      result.$2,
    );
  return saved;
}

/// Add/edit dialog for one material: name, category (existing
/// or a new one, created on save), image (device file or URL),
/// tags, price + currency, provider (presets or free text),
/// link, contact and stock.
class _MaterialDialog extends StatefulWidget {
  const _MaterialDialog({
    this.material,
    required this.categories,
    required this.repository,
    this.initialProviderContactId,
    this.initialProviderName,
  });

  final StudioMaterial? material;

  final List<String> categories;

  final StudioRepository repository;

  /// A provider contact to pre-link a new material to (the "+"
  /// on that contact's detail page). Ignored when the material
  /// already has its own provider link.
  final int? initialProviderContactId;

  /// That provider contact's name, for the provider field and
  /// the linked-provider row.
  final String? initialProviderName;

  @override
  State<_MaterialDialog> createState() => _MaterialDialogState();
}

class _MaterialDialogState extends State<_MaterialDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.material?.name ?? '',
  );
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.material?.tags ?? []).join(' '),
  );
  late final TextEditingController _priceController = TextEditingController(
    text: widget.material == null
        ? ''
        : widget.material!.price.toStringAsFixed(2),
  );
  late final TextEditingController _providerController = TextEditingController(
    text: widget.material?.provider ?? '',
  );
  late final TextEditingController _linkController = TextEditingController(
    text: widget.material?.link ?? '',
  );
  late final TextEditingController _contactController = TextEditingController(
    text: widget.material?.contact ?? '',
  );
  late final TextEditingController _urlController = TextEditingController();
  late final TextEditingController _newCategoryController =
      TextEditingController();

  late String? _category = widget.material?.category.isEmpty ?? true
      ? null
      : widget.material!.category;
  late StudioCurrency _currency =
      widget.material?.currency ?? StudioCurrency.mxn;
  late int _stock = widget.material?.stock ?? 0;
  late List<CharacterImage> _images = List<CharacterImage>.of(
    widget.material?.images ?? [],
  );
  late int? _providerContactId =
      widget.material?.providerContactId ?? widget.initialProviderContactId;
  late String? _providerContactName = widget.initialProviderName;

  String? _error;
  bool _busy = false;
  late bool _nsfw =
      widget.material?.id != null &&
      ContentMarks.instance.isElementNsfw('material:${widget.material!.id}');

  @override
  void initState() {
    super.initState();
    // Editing a material whose provider link came from another
    // place: resolve the contact's name for the linked row.
    if (_providerContactId != null && _providerContactName == null) {
      ContactRepository(
        database: widget.repository.database,
      ).get(_providerContactId!).then((contact) {
        if (mounted && contact != null) {
          setState(() => _providerContactName = contact.name);
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _tagsController.dispose();
    _priceController.dispose();
    _providerController.dispose();
    _linkController.dispose();
    _contactController.dispose();
    _urlController.dispose();
    _newCategoryController.dispose();
    super.dispose();
  }

  List<String> _parseTags(String text) {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String tag in text.split(RegExp(r'\s+'))) {
      final String trimmed = tag.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) tags.add(trimmed);
    }
    return tags;
  }

  Future<void> _pickFile() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick an image for this material',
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
        stored = await widget.repository.storeLocalMaterialFile(
          File(file.path!),
          file.name,
        );
      } else if (file.bytes != null) {
        stored = await widget.repository.storeLocalMaterialFileBytes(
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

  /// §255: import a material from its product link
  /// (Gumroad brushes/packs included) into this form;
  /// nothing saves until Save. Notes have no field here,
  /// so they are not invented into tags/contact.
  void _applyImported(ImportedProduct product) {
    setState(() {
      if (product.name.isNotEmpty) _nameController.text = product.name;
      if (product.provider.isNotEmpty) {
        _providerController.text = product.provider;
      }
      if (product.price != null) {
        _priceController.text = product.price!.toStringAsFixed(2);
      }
      if (product.currency.isNotEmpty) {
        _currency = StudioCurrency.fromCode(product.currency);
      }
      if (product.link.isNotEmpty) _linkController.text = product.link;
      if (product.imageUrl.isNotEmpty) {
        final CharacterImage image = CharacterImage.url(product.imageUrl);
        if (!_images.contains(image)) _images = [image, ..._images];
      }
    });
  }

  void _addUrl() {
    final String url = _urlController.text.trim();
    if (url.isEmpty) return;
    setState(() {
      _images = [..._images, CharacterImage.url(url)];
      _urlController.clear();
    });
  }

  Future<void> _save() async {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the material a name.');
      return;
    }
    final double? price = double.tryParse(
      _priceController.text.trim().replaceAll(',', '.'),
    );
    if (_priceController.text.trim().isNotEmpty &&
        (price == null || price < 0)) {
      setState(() => _error = 'The price must be a number (0 or more).');
      return;
    }
    String category = _category ?? '';
    final String newCategory = _newCategoryController.text.trim();
    if (newCategory.isNotEmpty) {
      category = newCategory;
      await widget.repository.insertMaterialCategory(newCategory);
    }
    if (!mounted) return;
    Navigator.of(context).pop((
      StudioMaterial(
        id: widget.material?.id,
        name: name,
        category: category,
        images: _images,
        tags: _parseTags(_tagsController.text),
        price: price ?? 0,
        currency: _currency,
        provider:
            _providerController.text.trim().isEmpty &&
                _providerContactName != null &&
                _providerContactName!.isNotEmpty
            ? _providerContactName!
            : _providerController.text.trim(),
        providerContactId: _providerContactId,
        link: _linkController.text.trim(),
        contact: _contactController.text.trim(),
        stock: _stock,
        createdAt: widget.material?.createdAt,
        updatedAt: widget.material?.updatedAt,
      ),
      _nsfw,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.material == null ? 'New material' : 'Edit material'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ImportProductLinkSection(onImported: _applyImported),
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: 'Name *',
                  hintText: context.tr('e.g. Watercolor paper A4'),
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: _category,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    child: Text(context.tr('Uncategorized')),
                  ),
                  for (final String category in widget.categories)
                    DropdownMenuItem(value: category, child: Text(category)),
                ],
                onChanged: (String? value) => setState(() => _category = value),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _newCategoryController,
                decoration: InputDecoration(
                  labelText: 'Or a new category',
                  hintText: context.tr('Created when you save'),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Images'),
                style: TextStyle(fontWeight: FontWeight.bold),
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
                    image: MaterialImageView(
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
              const SizedBox(height: 16),
              TagInput(controller: _tagsController, labelText: 'Tags'),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _priceController,
                      decoration: const InputDecoration(
                        labelText: 'Price',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 130,
                    child: DropdownButtonFormField<StudioCurrency>(
                      initialValue: _currency,
                      // The box is fixed-width and the selected
                      // label ('Mex$ MXN') is wider than the
                      // button row without this: it overflows
                      // instead of ellipsizing.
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
              TextField(
                controller: _providerController,
                decoration: const InputDecoration(
                  labelText: 'Provider / shop',
                  hintText: 'Amazon, AliExpress, …',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final String preset in materialProviderPresets)
                    ActionChip(
                      label: Text(preset),
                      onPressed: () =>
                          setState(() => _providerController.text = preset),
                    ),
                ],
              ),
              if (_providerContactId != null) ...[
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.person),
                    title: Text(
                      'Provider: ${_providerContactName ?? 'Linked contact'}',
                    ),
                    subtitle: Text(
                      context.tr(
                        'This material shows on the provider contact.',
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.tr('Unlink provider contact'),
                      onPressed: () => setState(() {
                        _providerContactId = null;
                        _providerContactName = null;
                      }),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _linkController,
                decoration: InputDecoration(
                  labelText: 'Link (optional)',
                  hintText: context.tr('Shop page URL'),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _contactController,
                decoration: InputDecoration(
                  labelText: 'Contact (optional)',
                  hintText: context.tr('Seller, shop phone, …'),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('Stock'),
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove),
                    tooltip: context.tr('One less'),
                    onPressed: _stock > 0
                        ? () => setState(() => _stock -= 1)
                        : null,
                  ),
                  Text(_stock.toString()),
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: context.tr('One more'),
                    onPressed: () => setState(() => _stock += 1),
                  ),
                ],
              ),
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

/// Manages the user-created material categories: add, rename
/// and delete. Deleting a category only removes it from the
/// list — materials that used it keep their category string.
class _CategoriesDialog extends StatefulWidget {
  const _CategoriesDialog({required this.repository});

  final StudioRepository repository;

  @override
  State<_CategoriesDialog> createState() => _CategoriesDialogState();
}

class _CategoriesDialogState extends State<_CategoriesDialog> {
  late Future<List<String>> _categoriesFuture = widget.repository
      .allMaterialCategories();

  final TextEditingController _newController = TextEditingController();

  @override
  void dispose() {
    _newController.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(
      () => _categoriesFuture = widget.repository.allMaterialCategories(),
    );
  }

  Future<void> _add() async {
    final String name = _newController.text.trim();
    if (name.isEmpty) return;
    await widget.repository.insertMaterialCategory(name);
    _newController.clear();
    _refresh();
  }

  Future<void> _rename(String oldName) async {
    final TextEditingController controller = TextEditingController(
      text: oldName,
    );
    final String? renamed = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Rename category')),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Name',
            border: OutlineInputBorder(),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(context.tr('Save')),
          ),
        ],
      ),
    );
    if (renamed == null || renamed.isEmpty || renamed == oldName) return;
    await widget.repository.renameMaterialCategory(oldName, renamed);
    _refresh();
  }

  Future<void> _delete(String name) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "$name"?'),
        content: Text(
          context.tr(
            'Materials in this category keep their category name — only the category itself is removed from the list.',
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
      await widget.repository.deleteMaterialCategory(name);
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Material categories')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _newController,
                    decoration: const InputDecoration(
                      labelText: 'New category',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _add, child: Text(context.tr('Add'))),
              ],
            ),
            const SizedBox(height: 16),
            FutureBuilder<List<String>>(
              future: _categoriesFuture,
              builder: (context, snapshot) {
                final List<String> categories = snapshot.data ?? [];
                if (categories.isEmpty) {
                  return Text(context.tr('No categories yet.'));
                }
                return Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: categories.length,
                    itemBuilder: (context, index) {
                      final String category = categories[index];
                      return ListTile(
                        title: Text(category),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit),
                              tooltip: context.tr('Rename'),
                              onPressed: () => _rename(category),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete),
                              tooltip: context.tr('Delete'),
                              onPressed: () => _delete(category),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Done')),
        ),
      ],
    );
  }
}
