import 'package:e1547/shared/data/l10n.dart';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Icons the user can pick for a new Feed/Creator category without
/// importing a file. Keys are persisted, so never rename a key.
const Map<String, IconData> customCategoryIcons = {
  'rss': Icons.rss_feed,
  'newspaper': Icons.newspaper,
  'music': Icons.music_note,
  'video': Icons.play_circle_outline,
  'games': Icons.sports_esports,
  'community': Icons.group_outlined,
  'projects': Icons.build_outlined,
  'palette': Icons.palette,
  'favorite': Icons.favorite,
  'star': Icons.star,
  'pets': Icons.pets,
  'book': Icons.menu_book,
  'comics': Icons.auto_stories,
  'image': Icons.image_outlined,
  'photo': Icons.photo_outlined,
  'movie': Icons.movie_outlined,
  'podcast': Icons.podcasts,
  'science': Icons.science_outlined,
  'school': Icons.school_outlined,
  'work': Icons.work_outline,
  'shopping': Icons.shopping_bag_outlined,
  'money': Icons.attach_money,
  'handshake': Icons.handshake,
  'swap': Icons.swap_horiz,
  'sparkles': Icons.auto_awesome,
  'folder': Icons.folder_outlined,
  'label': Icons.label_outlined,
  'bookmark': Icons.bookmark_border,
  'event': Icons.event_outlined,
  'place': Icons.place_outlined,
  'food': Icons.restaurant_outlined,
  'fitness': Icons.fitness_center,
  'code': Icons.code,
  'brush': Icons.brush_outlined,
  'animation': Icons.animation,
  'theater': Icons.theater_comedy_outlined,
  'nature': Icons.eco_outlined,
  'travel': Icons.flight_outlined,
  'health': Icons.favorite_border,
  'other': Icons.category_outlined,
};

IconData customCategoryIconData(String? iconName) =>
    customCategoryIcons[iconName] ?? Icons.category_outlined;

/// Renders a custom category's imported icon image, or its picked
/// built-in icon when no image was imported / the file is gone.
class CustomCategoryIcon extends StatefulWidget {
  const CustomCategoryIcon({super.key, required this.category, this.size = 24});

  final CustomCategoryDefinition category;
  final double size;

  @override
  State<CustomCategoryIcon> createState() => _CustomCategoryIconState();
}

class _CustomCategoryIconState extends State<CustomCategoryIcon> {
  Future<File?>? _fileFuture;

  @override
  void initState() {
    super.initState();
    _startLoad();
  }

  @override
  void didUpdateWidget(CustomCategoryIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) _startLoad();
  }

  void _startLoad() {
    final String? file = widget.category.iconFile;
    _fileFuture = file == null || file.isEmpty
        ? null
        : StudioRepository(
            database: context.read<AppStorage>().sqlite,
          ).localNotesFile(file);
  }

  @override
  Widget build(BuildContext context) {
    final Future<File?>? future = _fileFuture;
    if (future == null) {
      return Icon(
        customCategoryIconData(widget.category.iconName),
        size: widget.size,
      );
    }
    return FutureBuilder<File?>(
      future: future,
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        if (file == null) {
          return Icon(
            customCategoryIconData(widget.category.iconName),
            size: widget.size,
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(
            file,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => Icon(
              customCategoryIconData(widget.category.iconName),
              size: widget.size,
            ),
          ),
        );
      },
    );
  }
}

/// Stored custom categories for one scope. Settings may be absent in
/// narrow widget tests; assignment values still carry their label and
/// icon, so an absent registry only means no empty categories list.
List<CustomCategoryDefinition> storedCustomCategories(
  BuildContext context, {
  required bool creator,
}) {
  try {
    final Settings settings = context.read<Settings>();
    return decodeCustomCategories(
      creator
          ? settings.customCreatorCategories.value
          : settings.customFeedCategories.value,
    );
  } on Object {
    return const [];
  }
}

/// Opens the shared create-category dialog and, on success, registers
/// the category so it persists even before anything is assigned to it.
Future<CustomCategoryDefinition?> createCustomCategory(
  BuildContext context, {
  required bool creator,
  required Iterable<String> existingLabels,
}) async {
  final List<CustomCategoryDefinition> stored = storedCustomCategories(
    context,
    creator: creator,
  );
  final CustomCategoryDefinition? created =
      await showDialog<CustomCategoryDefinition>(
        context: context,
        builder: (context) => _CreateCustomCategoryDialog(
          title: creator ? 'New Creator category' : 'New feed category',
          existingLabels: {
            ...existingLabels.map((label) => label.trim().toLowerCase()),
            ...stored.map((category) => category.label.toLowerCase()),
          },
        ),
      );
  if (created == null || !context.mounted) return created;
  try {
    final Settings settings = context.read<Settings>();
    final ValueNotifier<List<String>> registry = creator
        ? settings.customCreatorCategories
        : settings.customFeedCategories;
    if (!registry.value.contains(created.encodedName)) {
      registry.value = [...registry.value, created.encodedName];
    }
  } on Object {
    // Narrow tests without Settings: the encoded assignment value is
    // still self-contained.
  }
  return created;
}

class _CreateCustomCategoryDialog extends StatefulWidget {
  const _CreateCustomCategoryDialog({
    required this.title,
    required this.existingLabels,
  });

  final String title;
  final Set<String> existingLabels;

  @override
  State<_CreateCustomCategoryDialog> createState() =>
      _CreateCustomCategoryDialogState();
}

class _CreateCustomCategoryDialogState
    extends State<_CreateCustomCategoryDialog> {
  final TextEditingController _nameController = TextEditingController();
  String _iconName = 'other';
  String? _iconFile;
  String? _error;
  bool _importing = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _importIcon() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Import category icon',
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        withData: true,
      );
    } on Object catch (error) {
      if (mounted) setState(() => _error = 'Could not pick a file: $error');
      return;
    }
    final List<PlatformFile> picked = result?.files ?? const [];
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final PlatformFile file = picked.first;
      final StudioRepository repository = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final String stored;
      if (file.bytes != null) {
        stored = await repository.storeLocalNotesFileBytes(
          file.bytes!,
          file.name,
        );
      } else if (file.path != null) {
        stored = await repository.storeLocalNotesFile(
          File(file.path!),
          file.name,
        );
      } else {
        throw Exception('the picked file has no readable data');
      }
      if (!mounted) return;
      setState(() {
        _iconFile = stored;
        _importing = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _error = 'Could not import the icon: $error';
      });
    }
  }

  void _create() {
    final String label = _nameController.text.trim();
    if (label.isEmpty) {
      setState(() => _error = 'Enter a category name.');
      return;
    }
    if (widget.existingLabels.contains(label.toLowerCase())) {
      setState(() => _error = 'That category already exists.');
      return;
    }
    Navigator.of(context).pop(
      CustomCategoryDefinition(
        label: label,
        iconName: _iconName,
        iconFile: _iconFile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final CustomCategoryDefinition preview = CustomCategoryDefinition(
      label: _nameController.text.trim().isEmpty
          ? 'Category'
          : _nameController.text.trim(),
      iconName: _iconName,
      iconFile: _iconFile,
    );
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Category name',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _create(),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  CustomCategoryIcon(category: preview, size: 32),
                  const SizedBox(width: 12),
                  Expanded(child: Text(preview.label)),
                  OutlinedButton.icon(
                    onPressed: _importing ? null : _importIcon,
                    icon: const Icon(Icons.upload_file),
                    label: Text(_importing ? 'Importing…' : 'Import icon'),
                  ),
                ],
              ),
              if (_iconFile != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(() => _iconFile = null),
                    child: Text(context.tr('Use available icon instead')),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(context.tr('Available icons'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final MapEntry<String, IconData> entry
                      in customCategoryIcons.entries)
                    ChoiceChip(
                      label: Icon(entry.value, size: 20),
                      selected: _iconFile == null && _iconName == entry.key,
                      onSelected: (_) => setState(() {
                        _iconName = entry.key;
                        _iconFile = null;
                        _error = null;
                      }),
                    ),
                ],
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
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _create, child: Text(context.tr('Create'))),
      ],
    );
  }
}

const String _createCreatorCategoryValue = '__create_creator_category__';

/// Creator category picker: built-ins, stored user categories, and
/// Create new category (available icon or imported icon image).
class CreatorCategoryDropdown extends StatelessWidget {
  const CreatorCategoryDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    this.labelText = 'Category',
    this.outlined = false,
  });

  final PublishedWorkKind value;
  final ValueChanged<PublishedWorkKind> onChanged;
  final String labelText;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final List<CustomCategoryDefinition> stored = storedCustomCategories(
      context,
      creator: true,
    );
    final List<PublishedWorkKind> options = [
      ...PublishedWorkKind.values,
      for (final CustomCategoryDefinition definition in stored)
        PublishedWorkKind.custom(definition),
      if (value.isCustom &&
          !stored.any((definition) => definition.encodedName == value.name))
        value,
    ];
    return DropdownButtonFormField<String>(
      key: ValueKey<String>('creator-category-${value.name}'),
      initialValue: value.name,
      decoration: InputDecoration(
        labelText: labelText,
        border: outlined ? const OutlineInputBorder() : null,
      ),
      items: [
        for (final PublishedWorkKind kind in options)
          DropdownMenuItem<String>(
            value: kind.name,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (kind.custom != null)
                  CustomCategoryIcon(category: kind.custom!, size: 20)
                else
                  Icon(publishedWorkKindIcon(kind), size: 20),
                const SizedBox(width: 8),
                Text(kind.label),
              ],
            ),
          ),
        DropdownMenuItem<String>(
          value: _createCreatorCategoryValue,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, size: 20),
              SizedBox(width: 8),
              Text(context.tr('Create new category…')),
            ],
          ),
        ),
      ],
      onChanged: (String? selected) async {
        if (selected == null) return;
        if (selected != _createCreatorCategoryValue) {
          final PublishedWorkKind? kind = PublishedWorkKind.fromName(selected);
          if (kind != null) onChanged(kind);
          return;
        }
        final CustomCategoryDefinition? created = await createCustomCategory(
          context,
          creator: true,
          existingLabels: options.map((kind) => kind.label),
        );
        if (created != null) {
          onChanged(PublishedWorkKind.custom(created));
        }
      },
    );
  }
}

const String _createFeedCategoryValue = '__create_feed_category__';

IconData feedCategoryIconData(FeedCategory category) => switch (category) {
  FeedCategory.news => Icons.newspaper,
  FeedCategory.music => Icons.music_note,
  FeedCategory.videos => Icons.play_circle_outline,
  FeedCategory.projects => Icons.build_outlined,
  FeedCategory.games => Icons.sports_esports,
  FeedCategory.community => Icons.group_outlined,
  FeedCategory.general => Icons.rss_feed,
  _ => customCategoryIconData(category.custom?.iconName),
};

/// Feed category picker shared by feeds, journals and stories:
/// built-ins, stored user categories, and Create new category.
class FeedCategoryDropdown extends StatelessWidget {
  const FeedCategoryDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    this.labelText = 'Category',
    this.outlined = false,
    this.enabled = true,
    this.keySuffix = '',
  });

  final FeedCategory value;
  final ValueChanged<FeedCategory>? onChanged;
  final String labelText;
  final bool outlined;
  final bool enabled;
  final String keySuffix;

  @override
  Widget build(BuildContext context) {
    final List<CustomCategoryDefinition> stored = storedCustomCategories(
      context,
      creator: false,
    );
    final List<FeedCategory> options = [
      ...FeedCategory.values,
      for (final CustomCategoryDefinition definition in stored)
        FeedCategory.custom(definition),
      if (value.isCustom &&
          !stored.any((definition) => definition.encodedName == value.name))
        value,
    ];
    return DropdownButtonFormField<String>(
      // Narrow phones: without this the selected row
      // overflows the dialog (191px at 360 wide).
      isExpanded: true,
      key: ValueKey<String>('feed-category-$keySuffix-${value.name}'),
      initialValue: value.name,
      decoration: InputDecoration(
        labelText: labelText,
        border: outlined ? const OutlineInputBorder() : null,
      ),
      items: [
        for (final FeedCategory category in options)
          DropdownMenuItem<String>(
            value: category.name,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (category.custom != null)
                  CustomCategoryIcon(category: category.custom!, size: 20)
                else
                  Icon(feedCategoryIconData(category), size: 20),
                const SizedBox(width: 8),
                Text(category.label),
              ],
            ),
          ),
        DropdownMenuItem<String>(
          value: _createFeedCategoryValue,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, size: 20),
              SizedBox(width: 8),
              Text(context.tr('Create new category…')),
            ],
          ),
        ),
      ],
      onChanged: !enabled || onChanged == null
          ? null
          : (String? selected) async {
              if (selected == null) return;
              if (selected != _createFeedCategoryValue) {
                onChanged!(FeedCategory.fromName(selected));
                return;
              }
              final CustomCategoryDefinition? created =
                  await createCustomCategory(
                    context,
                    creator: false,
                    existingLabels: options.map((category) => category.label),
                  );
              if (created != null) {
                onChanged!(FeedCategory.custom(created));
              }
            },
    );
  }
}
