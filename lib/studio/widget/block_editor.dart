import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The shared text/block editor (round 25) — the ONE text engine
/// for every section that involves writing text.
///
/// The Journal editor, Lore/Wiki entries and (wave 3) story
/// chapters all write the same shape: an ordered list of
/// [JournalBlock]s (text, image, character, post, reference,
/// context). Do NOT build a second text editor for any section —
/// reuse this widget.
///
/// ## Public API (for wave-3 story chapters)
///
/// ```dart
/// BlockEditor(
///   initialBlocks: chapter.displayBlocks,
///   onChanged: (blocks) => _blocks = blocks,
/// )
/// ```
///
/// - [initialBlocks] is the starting content (a body-only chapter
///   passes `chapter.displayBlocks` — one text block from the
///   body; the editor never sees the plain body).
/// - [onChanged] fires with the full new list on every edit,
///   add, delete and reorder — the caller owns persistence
///   (save `blocks` to the `blocks` column; keep `body` in sync
///   with the joined text blocks when the row still carries one).
/// - The editor owns its own state after construction: later
///   changes to [initialBlocks] do not reset it. Rebuild the
///   widget (new key) to load different content.
/// - [enabled] disables all editing controls (read-only preview
///   of the editing layout); use [BlockListView] for plain
///   display instead.
///
/// ## Blocks
///
/// - Text: edited inline in a TextField.
/// - Image: a direct image URL, a post link (kind `url` /
///   `post`), or a local file picked from the device (kind
///   `file` — copied into the `studio_notes/` folder by
///   [StudioRepository.storeLocalNotesFile], so the block keeps
///   working after the picker is gone), with an optional
///   caption. A lone image block renders large, like a pool
///   image; consecutive image blocks render as a grid.
/// - Image grid: several images shown together in a grid —
///   pick files, image URLs or post links into one block.
/// - Character / Reference / Context: picked from a dialog over
///   the local gallery / references / lore entries. A Context
///   block links to a Lore/Wiki entry.
/// - Post: a gallery post link, pasted as a URL.
/// - Link: a URL rendered as a card (favicon, title, host,
///   description) — never bare text with a hyperlink; the title
///   and description are the user's own words.
///
/// Reordering is one interaction everywhere: the drag handle
/// ([Icons.drag_handle]) on every block row, via
/// [ReorderableListView].
class BlockEditor extends StatefulWidget {
  const BlockEditor({
    super.key,
    required this.initialBlocks,
    required this.onChanged,
    this.enabled = true,
  });

  /// The blocks the editor starts with.
  final List<JournalBlock> initialBlocks;

  /// Fires with the full new list on every edit, add, delete
  /// and reorder.
  final ValueChanged<List<JournalBlock>> onChanged;

  /// False disables every editing control.
  final bool enabled;

  @override
  State<BlockEditor> createState() => _BlockEditorState();
}

class _BlockEditorState extends State<BlockEditor> {
  late final List<_EditableBlock> _blocks = widget.initialBlocks
      .map(_EditableBlock.fromBlock)
      .toList();

  List<JournalBlock> get _plainBlocks =>
      _blocks.map((block) => block.block).toList();

  void _emit() => widget.onChanged(_plainBlocks);

  void _addBlock(JournalBlock block) {
    setState(() {
      _blocks.add(_EditableBlock.fromBlock(block));
    });
    _emit();
  }

  Future<void> _addBlockOfType(JournalBlockType type) async {
    final JournalBlock? block = await _pickBlockOfType(context, type);
    if (block != null) _addBlock(block);
  }

  void _removeBlock(int index) {
    setState(() {
      _blocks[index].dispose();
      _blocks.removeAt(index);
    });
    _emit();
  }

  void _reorderBlock(int oldIndex, int newIndex) {
    if (!widget.enabled) return;
    // onReorderItem already adjusts newIndex for the removed
    // item at oldIndex.
    setState(() {
      final _EditableBlock block = _blocks.removeAt(oldIndex);
      _blocks.insert(newIndex, block);
    });
    _emit();
  }

  void _updateText(int index, String text) {
    setState(() {
      _blocks[index] = _blocks[index].withText(text);
    });
    _emit();
  }

  void _updateImageCaption(int index, String caption) {
    setState(() {
      _blocks[index] = _blocks[index].withImageCaption(caption);
    });
    _emit();
  }

  void _updateBlock(int index, JournalBlock block) {
    setState(() {
      _blocks[index] = _blocks[index].withBlock(block);
    });
    _emit();
  }

  @override
  void dispose() {
    for (final _EditableBlock block in _blocks) {
      block.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _blocks.length,
          onReorderItem: _reorderBlock,
          itemBuilder: (context, index) {
            final _EditableBlock editable = _blocks[index];
            return _BlockRow(
              key: ValueKey(editable.id),
              index: index,
              block: editable.block,
              controller: editable.controller,
              enabled: widget.enabled,
              onTextChanged: (value) => _updateText(index, value),
              onCaptionChanged: (value) => _updateImageCaption(index, value),
              onBlockChanged: (block) => _updateBlock(index, block),
              onDelete: () => _removeBlock(index),
            );
          },
        ),
        if (_blocks.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(context.tr('No blocks yet — add a text, image or link below.'),
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<JournalBlockType>(
            enabled: widget.enabled,
            tooltip: context.tr('Add block'),
            onSelected: _addBlockOfType,
            itemBuilder: (context) => [
              for (final JournalBlockType type in JournalBlockType.values)
                PopupMenuItem<JournalBlockType>(
                  value: type,
                  child: ListTile(
                    leading: Icon(_blockIcon(type)),
                    title: Text('Add ${type.label}'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
            ],
            child: Chip(
              avatar: Icon(Icons.add),
              label: Text(context.tr('Add block')),
            ),
          ),
        ),
      ],
    );
  }
}

/// Picks/builds one block of [type] through the same dialogs
/// the Add block menu uses — shared by the editor and by table
/// cells (§143), so an element inside a cell is picked exactly
/// like a top-level block. Null when cancelled.
Future<JournalBlock?> _pickBlockOfType(
  BuildContext context,
  JournalBlockType type,
) async {
  switch (type) {
    case JournalBlockType.text:
      return JournalBlock.text('');
    case JournalBlockType.heading:
      return _showAddHeadingDialog(context);
    case JournalBlockType.table:
      return _showAddTableDialog(context);
    case JournalBlockType.image:
      return _showAddImageDialog(context);
    case JournalBlockType.grid:
      return _showAddGridDialog(context);
    case JournalBlockType.character:
      final int? id = await _showCharacterPickerDialog(context);
      return id == null ? null : JournalBlock.character(id);
    case JournalBlockType.post:
      final String? url = await _showAddPostDialog(context);
      return url == null ? null : JournalBlock.post(url);
    case JournalBlockType.reference:
      final int? id = await _showReferencePickerDialog(context);
      return id == null ? null : JournalBlock.reference(id);
    case JournalBlockType.context:
      final int? id = await _showLorePickerDialog(context);
      return id == null ? null : JournalBlock.context(id);
    case JournalBlockType.folder:
      final SectionFolder? folder = await _showFolderPickerDialog(context);
      return folder == null
          ? null
          : JournalBlock.folder(folder.id, folder.section);
    case JournalBlockType.comic:
      final CreatorComic? comic = await _showComicPickerDialog(context);
      return comic == null ? null : JournalBlock.comic(comic.id, comic.scope);
    case JournalBlockType.material:
    case JournalBlockType.template:
    case JournalBlockType.work:
    case JournalBlockType.manual:
      final int? id = await _showCreatorItemPickerDialog(context, type);
      return id == null ? null : JournalBlock.creatorItem(type, id);
    case JournalBlockType.video:
      return _showAddVideoDialog(context);
    case JournalBlockType.music:
      return _showAddVideoDialog(context, music: true);
    case JournalBlockType.link:
      return _showAddLinkDialog(context);
    case JournalBlockType.file:
      return _pickFileBlock(context);
  }
}

/// The icon for a block type, shared by the editor and the
/// renderer.
IconData _blockIcon(JournalBlockType type) => switch (type) {
  JournalBlockType.text => Icons.text_fields,
  JournalBlockType.heading => Icons.title,
  JournalBlockType.image => Icons.image,
  JournalBlockType.grid => Icons.grid_view,
  JournalBlockType.table => Icons.table_chart,
  JournalBlockType.character => Icons.person,
  JournalBlockType.post => Icons.photo,
  JournalBlockType.reference => Icons.bookmark,
  JournalBlockType.context => Icons.menu_book,
  JournalBlockType.folder => Icons.folder_outlined,
  JournalBlockType.comic => Icons.auto_stories,
  JournalBlockType.material => Icons.inventory_2_outlined,
  JournalBlockType.template => Icons.description_outlined,
  JournalBlockType.work => Icons.assignment_outlined,
  JournalBlockType.manual => Icons.palette_outlined,
  JournalBlockType.video => Icons.videocam,
  JournalBlockType.music => Icons.music_note,
  JournalBlockType.link => Icons.link,
  JournalBlockType.file => Icons.attach_file,
};

/// One block plus the TextField controller of its text, so a
/// drag reorder carries the edited text along with the block.
/// [id] is stable across edits (a new [_EditableBlock] is made
/// on every keystroke) so the row's key — and the text field's
/// focus — survives typing.
class _EditableBlock {
  _EditableBlock({required this.block, this.controller, Object? id})
    : id = id ?? Object();

  factory _EditableBlock.fromBlock(JournalBlock block) => _EditableBlock(
    block: block,
    controller:
        block.type == JournalBlockType.text ||
            block.type == JournalBlockType.heading
        ? TextEditingController(text: block.text)
        : null,
  );

  /// Stable identity for the row's key.
  final Object id;

  final JournalBlock block;

  final TextEditingController? controller;

  _EditableBlock withText(String text) {
    final Map<String, Object?> data = {...block.data, 'text': text}
      ..remove('spans');
    return _EditableBlock(
      block: block.copyWith(data: data),
      controller: controller,
      id: id,
    );
  }

  _EditableBlock withImageCaption(String caption) {
    final Map<String, Object?> data = {...block.data, 'caption': caption}
      ..remove('captionSpans');
    return _EditableBlock(
      block: block.copyWith(data: data),
      controller: controller,
      id: id,
    );
  }

  /// Replaces the whole block (grid / link edits) keeping the
  /// row's stable id — and the text controller, which is null
  /// for non-text blocks anyway.
  _EditableBlock withBlock(JournalBlock block) =>
      _EditableBlock(block: block, controller: controller, id: id);

  void dispose() => controller?.dispose();
}

/// One row of the editor: drag handle + the block's editing
/// controls + delete.
class _BlockRow extends StatelessWidget {
  const _BlockRow({
    super.key,
    required this.index,
    required this.block,
    required this.controller,
    required this.enabled,
    required this.onTextChanged,
    required this.onCaptionChanged,
    required this.onBlockChanged,
    required this.onDelete,
  });

  /// The row's index in the reorderable list, for the drag
  /// handle.
  final int index;

  final JournalBlock block;

  final TextEditingController? controller;

  final bool enabled;

  final ValueChanged<String> onTextChanged;

  final ValueChanged<String> onCaptionChanged;

  /// Fires with the whole new block when a grid or link row
  /// edits it (text / caption edits use the field callbacks).
  final ValueChanged<JournalBlock> onBlockChanged;

  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IgnorePointer(
              ignoring: !enabled,
              child: ReorderableDragStartListener(
                index: index,
                child: const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Icon(Icons.drag_handle),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(child: _editorForBlock(context)),
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: context.tr('Delete block'),
              onPressed: enabled ? onDelete : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _editorForBlock(BuildContext context) {
    switch (block.type) {
      case JournalBlockType.text:
        return TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Text',
            border: OutlineInputBorder(),
          ),
          maxLines: null,
          minLines: 3,
          enabled: enabled,
          onChanged: onTextChanged,
        );
      case JournalBlockType.heading:
        return _HeadingBlockEditor(
          block: block,
          controller: controller,
          enabled: enabled,
          onTextChanged: onTextChanged,
          onBlockChanged: onBlockChanged,
        );
      case JournalBlockType.table:
        return _TableBlockEditor(
          block: block,
          enabled: enabled,
          onChanged: onBlockChanged,
        );
      case JournalBlockType.image:
        return _ImageBlockEditor(
          block: block,
          enabled: enabled,
          onCaptionChanged: onCaptionChanged,
        );
      case JournalBlockType.grid:
        return _GridBlockEditor(
          block: block,
          enabled: enabled,
          onChanged: onBlockChanged,
        );
      case JournalBlockType.character:
        return _CoverLinkedBlockEditor(
          label: context.tr('Character'),
          icon: Icons.person,
          block: block,
          enabled: enabled,
          titleFuture: _characterName(context, block.characterId),
          coverFuture: _characterCover(context, block.characterId),
          onCaptionChanged: onCaptionChanged,
          onPreviewTap: block.characterId == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        CharacterDetailPage(characterId: block.characterId!),
                  ),
                ),
        );
      case JournalBlockType.post:
        return _CoverLinkedBlockEditor(
          label: context.tr('Post'),
          icon: Icons.photo,
          block: block,
          enabled: enabled,
          titleFuture: Future.value(
            linkHost(block.postUrl ?? '').isEmpty
                ? (block.postUrl ?? '')
                : linkHost(block.postUrl ?? ''),
          ),
          coverFuture: Future.value(
            (block.postUrl ?? '').isEmpty
                ? null
                : CoverImage(
                    image: NoteImage.post(block.postUrl!),
                    interactive: false,
                  ),
          ),
          onCaptionChanged: onCaptionChanged,
          onPreviewTap: (block.postUrl ?? '').isEmpty
              ? null
              : () => openInlineLink(context, block.postUrl!),
        );
      case JournalBlockType.reference:
        return _CoverLinkedBlockEditor(
          label: context.tr('Reference'),
          icon: Icons.bookmark,
          block: block,
          enabled: enabled,
          titleFuture: _referenceTitle(context, block.referenceId),
          coverFuture: _referenceCover(context, block.referenceId),
          onCaptionChanged: onCaptionChanged,
          onPreviewTap: block.referenceId == null
              ? null
              : () async {
                  final StudioReference? reference = await _repoOf(
                    context,
                  ).getReference(block.referenceId!);
                  if (reference == null || !context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ReferenceViewerPage(reference: reference),
                    ),
                  );
                },
        );
      case JournalBlockType.folder:
        return _CoverLinkedBlockEditor(
          label: context.tr('Folder'),
          icon: Icons.folder_outlined,
          block: block,
          enabled: enabled,
          titleFuture: _folderTitle(block.folderId),
          coverFuture: _folderCover(block.folderId),
          onCaptionChanged: onCaptionChanged,
          onPreviewTap: block.folderId == null
              ? null
              : () async {
                  final SectionFolder? folder = await SectionFoldersStore.byId(
                    block.folderId!,
                  );
                  if (folder == null || !context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SectionFoldersPage(
                        section: folder.section,
                        label: folder.title,
                        parentId: folder.id,
                      ),
                    ),
                  );
                },
        );
      case JournalBlockType.comic:
        return _CoverLinkedBlockEditor(
          label: block.comicScope == 'fiction'
              ? 'Comic — Fiction'
              : 'Comic — Creator',
          icon: Icons.auto_stories,
          block: block,
          enabled: enabled,
          titleFuture: _comicTitle(block.comicId),
          coverFuture: _comicCover(block.comicId),
          onCaptionChanged: onCaptionChanged,
          onPreviewTap: block.comicId == null
              ? null
              : () async {
                  final CreatorComic? comic = (await CreatorComicsStore.all())
                      .where((candidate) => candidate.id == block.comicId)
                      .firstOrNull;
                  if (comic == null || !context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CreatorComicReaderPage(comic: comic),
                    ),
                  );
                },
        );
      case JournalBlockType.material:
      case JournalBlockType.template:
      case JournalBlockType.work:
      case JournalBlockType.manual:
        return _CoverLinkedBlockEditor(
          label: block.type.label,
          icon: _blockIcon(block.type),
          block: block,
          enabled: enabled,
          titleFuture: _creatorItemTitle(context, block),
          coverFuture: _creatorItemCover(context, block),
          onCaptionChanged: onCaptionChanged,
          onPreviewTap: () => _openCreatorItem(context, block),
        );
      case JournalBlockType.context:
        return _CoverLinkedBlockEditor(
          label: context.tr('Context — Lore / Wiki'),
          icon: Icons.menu_book,
          block: block,
          enabled: enabled,
          titleFuture: _loreTitle(context, block.loreEntryId),
          coverFuture: _loreCover(context, block.loreEntryId),
          onCaptionChanged: onCaptionChanged,
          onPreviewTap: block.loreEntryId == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        LoreEntryDetailPage(entryId: block.loreEntryId!),
                  ),
                ),
        );
      case JournalBlockType.video:
        return _VideoBlockEditor(
          block: block,
          enabled: enabled,
          onChanged: onBlockChanged,
        );
      case JournalBlockType.music:
        return _VideoBlockEditor(
          block: block,
          enabled: enabled,
          onChanged: onBlockChanged,
          music: true,
        );
      case JournalBlockType.file:
        return _FileBlockEditor(
          block: block,
          enabled: enabled,
          onCaptionChanged: onCaptionChanged,
        );
      case JournalBlockType.link:
        return _LinkBlockEditor(
          block: block,
          enabled: enabled,
          onChanged: onBlockChanged,
        );
    }
  }
}

Future<String> _characterName(BuildContext context, int? id) async {
  if (id == null) return 'Unknown character';
  final StudioCharacter? character = await CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  ).get(id);
  return character?.name ?? 'Unknown character';
}

Future<String> _referenceTitle(BuildContext context, int? id) async {
  if (id == null) return 'Unknown reference';
  final StudioReference? reference = await StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).getReference(id);
  return reference?.title ?? 'Unknown reference';
}

Future<String> _loreTitle(BuildContext context, int? id) async {
  if (id == null) return 'Unknown lore entry';
  final LoreEntry? entry = await StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).getLoreEntry(id);
  return entry?.title ?? 'Unknown lore entry';
}

/// The editor view of an image block: kind + value + an
/// editable caption. Stateful so the caption field keeps its
/// controller (and focus) while the block updates underneath.
class _ImageBlockEditor extends StatefulWidget {
  const _ImageBlockEditor({
    required this.block,
    required this.enabled,
    required this.onCaptionChanged,
  });

  final JournalBlock block;

  final bool enabled;

  final ValueChanged<String> onCaptionChanged;

  @override
  State<_ImageBlockEditor> createState() => _ImageBlockEditorState();
}

class _ImageBlockEditorState extends State<_ImageBlockEditor> {
  late final TextEditingController _captionController = TextEditingController(
    text: widget.block.imageCaption ?? '',
  );

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.image),
            const SizedBox(width: 8),
            Expanded(
              child: Text(switch (widget.block.imageKind) {
                'post' => 'Post link',
                'file' => 'Local file',
                _ => 'Image URL',
              }, style: Theme.of(context).textTheme.titleSmall),
            ),
          ],
        ),
        // The image itself, in a grid-style tile — the block
        // used to show only the raw value (a timestamped file
        // name for a local file), so a picked file looked dead
        // in the editor even though it had stored fine.
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 16 / 9,
          child: _ImageBlockPreview(block: widget.block),
        ),
        const SizedBox(height: 4),
        Text(
          _blockFileName(widget.block),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _captionController,
          decoration: const InputDecoration(
            labelText: 'Caption (optional)',
            border: OutlineInputBorder(),
          ),
          enabled: widget.enabled,
          onChanged: widget.onCaptionChanged,
        ),
      ],
    );
  }
}

/// The editor view of an image-grid block: how many images
/// it holds, small previews, and an Edit button that reopens
/// the grid dialog with the current images.
class _GridBlockEditor extends StatefulWidget {
  const _GridBlockEditor({
    required this.block,
    required this.enabled,
    required this.onChanged,
  });

  final JournalBlock block;

  final bool enabled;

  final ValueChanged<JournalBlock> onChanged;

  @override
  State<_GridBlockEditor> createState() => _GridBlockEditorState();
}

class _GridBlockEditorState extends State<_GridBlockEditor> {
  late final TextEditingController _captionController = TextEditingController(
    text: widget.block.blockCaption ?? '',
  );

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final JournalBlock block = widget.block;
    final bool enabled = widget.enabled;
    final ValueChanged<JournalBlock> onChanged = widget.onChanged;
    final List<JournalBlock> images = block.gridElements;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.grid_view),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Grid — ${images.length} element${images.length == 1 ? '' : 's'}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            TextButton.icon(
              onPressed: enabled
                  ? () async {
                      final JournalBlock? updated = await _showAddGridDialog(
                        context,
                        initial: images,
                      );
                      if (updated != null) {
                        onChanged(
                          JournalBlock.grid(
                            updated.gridElements,
                            caption: block.blockCaption,
                          ),
                        );
                      }
                    }
                  : null,
              icon: const Icon(Icons.edit),
              label: Text(context.tr('Edit')),
            ),
          ],
        ),
        if (images.isNotEmpty) ...[
          const SizedBox(height: 8),
          // Wrap, not a GridView: a shrink-wrapped GridView
          // inside a dialog measures intrinsically and throws;
          // the grid dialog itself uses this same Wrap.
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final JournalBlock image in images)
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    margin: EdgeInsets.zero,
                    child: image.type == JournalBlockType.image
                        ? _ImageBlockPreview(block: image)
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(_blockIcon(image.type)),
                              Text(
                                image.blockCaption ?? image.type.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _captionController,
          decoration: const InputDecoration(
            labelText: 'Caption (optional)',
            border: OutlineInputBorder(),
          ),
          enabled: enabled,
          onChanged: (value) => onChanged(
            JournalBlock.grid(
              images,
              caption: value.trim().isEmpty ? null : value.trim(),
            ),
          ),
        ),
      ],
    );
  }
}

/// The editor view of a link block: the URL plus the card's
/// title and description, all editable inline. Stateful so the
/// fields keep their controllers (and focus) while the block
/// updates underneath.
class _LinkBlockEditor extends StatefulWidget {
  const _LinkBlockEditor({
    required this.block,
    required this.enabled,
    required this.onChanged,
  });

  final JournalBlock block;

  final bool enabled;

  final ValueChanged<JournalBlock> onChanged;

  @override
  State<_LinkBlockEditor> createState() => _LinkBlockEditorState();
}

class _LinkBlockEditorState extends State<_LinkBlockEditor> {
  late final TextEditingController _urlController = TextEditingController(
    text: widget.block.linkUrl ?? '',
  );

  late final TextEditingController _titleController = TextEditingController(
    text: widget.block.linkTitle ?? '',
  );

  late final TextEditingController _descriptionController =
      TextEditingController(text: widget.block.linkDescription ?? '');

  late final TextEditingController _captionController = TextEditingController(
    text: widget.block.blockCaption ?? '',
  );

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _captionController.dispose();
    super.dispose();
  }

  void _emit() {
    final String url = _urlController.text.trim();
    final String title = _titleController.text.trim();
    final String description = _descriptionController.text.trim();
    widget.onChanged(
      JournalBlock.link(
        url: url,
        title: title.isEmpty ? null : title,
        description: description.isEmpty ? null : description,
        caption: _captionController.text.trim().isEmpty
            ? null
            : _captionController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            const Icon(Icons.link),
            const SizedBox(width: 8),
            Expanded(
              child: Text(context.tr('Link'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ],
        ),
        // Real preview (§166): the site's favicon + host, like
        // the card when reading; tap opens the link.
        if (_urlController.text.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          InkWell(
            onTap: () => openInlineLink(context, _urlController.text.trim()),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: SiteLinkFavicon(
                    url: _urlController.text.trim(),
                    size: 48,
                    fallbackSize: 40,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    linkHost(_urlController.text.trim()).isEmpty
                        ? _urlController.text.trim()
                        : linkHost(_urlController.text.trim()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(Icons.open_in_new, size: 18),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _urlController,
          decoration: const InputDecoration(
            labelText: 'Link URL *',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
          enabled: widget.enabled,
          onChanged: (_) {
            setState(() {});
            _emit();
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _titleController,
          decoration: const InputDecoration(
            labelText: 'Card title (optional)',
            border: OutlineInputBorder(),
          ),
          enabled: widget.enabled,
          onChanged: (_) => _emit(),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _descriptionController,
          decoration: const InputDecoration(
            labelText: 'Card description (optional)',
            border: OutlineInputBorder(),
          ),
          maxLines: 2,
          enabled: widget.enabled,
          onChanged: (_) => _emit(),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _captionController,
          decoration: const InputDecoration(
            labelText: 'Caption (optional)',
            border: OutlineInputBorder(),
          ),
          enabled: widget.enabled,
          onChanged: (_) => _emit(),
        ),
      ],
    );
  }
}

/// The editor view of a heading block: the text field (same
/// controller pattern as a text block) plus the level picker —
/// H1 largest, H6 smallest, matching the renderer.
class _HeadingBlockEditor extends StatelessWidget {
  const _HeadingBlockEditor({
    required this.block,
    required this.controller,
    required this.enabled,
    required this.onTextChanged,
    required this.onBlockChanged,
  });

  final JournalBlock block;

  final TextEditingController? controller;

  final bool enabled;

  final ValueChanged<String> onTextChanged;

  final ValueChanged<JournalBlock> onBlockChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Heading',
            border: OutlineInputBorder(),
          ),
          enabled: enabled,
          onChanged: onTextChanged,
        ),
        const SizedBox(height: 8),
        DropdownButton<int>(
          value: block.headingLevel,
          items: [
            for (int level = 1; level <= 6; level++)
              DropdownMenuItem<int>(
                value: level,
                child: Text('Heading $level'),
              ),
          ],
          onChanged: enabled
              ? (level) {
                  if (level == null) return;
                  onBlockChanged(
                    block.copyWith(data: {...block.data, 'level': level}),
                  );
                }
              : null,
        ),
      ],
    );
  }
}

/// The editor view of a table block: one text field per cell
/// (first row is the header when [JournalBlock.tableHasHeader]
/// is true), with buttons to add a row or a column and a
/// header toggle — the same block a wiki import produces, so a
/// journal or story can carry a real table too. Each cell can
/// also carry element blocks (§143: image, post, character,
/// link…), picked through the same dialogs as top-level
/// blocks.
class _TableBlockEditor extends StatelessWidget {
  const _TableBlockEditor({
    required this.block,
    required this.enabled,
    required this.onChanged,
  });

  final JournalBlock block;

  final bool enabled;

  final ValueChanged<JournalBlock> onChanged;

  List<List<String>> get _rows {
    final List<List<String>> rows = block.tableRows;
    if (rows.isEmpty) {
      return [
        [''],
      ];
    }
    return rows;
  }

  void _emit(
    List<List<String>> rows, {
    bool? hasHeader,
    List<List<List<JournalBlock>>>? cellBlocks,
  }) {
    final List<List<List<JournalTextSpan>>> oldSpans = block.tableCellSpans;
    final List<List<List<JournalTextSpan>>> cellSpans = [
      for (int r = 0; r < rows.length; r++)
        [
          for (int c = 0; c < rows[r].length; c++)
            if (r < oldSpans.length &&
                c < oldSpans[r].length &&
                oldSpans[r][c].map((span) => span.text).join() == rows[r][c])
              oldSpans[r][c]
            else
              [JournalTextSpan(text: rows[r][c])],
        ],
    ];
    final List<List<List<JournalBlock>>> oldBlocks =
        cellBlocks ?? block.tableCellBlocks;
    onChanged(
      JournalBlock.table(
        rows,
        hasHeader: hasHeader ?? block.tableHasHeader,
        caption: block.blockCaption,
        cellSpans: cellSpans,
        cellBlocks: [
          for (int r = 0; r < rows.length; r++)
            [
              for (int c = 0; c < rows[r].length; c++)
                r < oldBlocks.length && c < oldBlocks[r].length
                    ? oldBlocks[r][c]
                    : const <JournalBlock>[],
            ],
        ],
      ),
    );
  }

  List<List<List<JournalBlock>>> _cellBlocksCopy() => [
    for (final List<List<JournalBlock>> row in block.tableCellBlocks)
      [for (final List<JournalBlock> cell in row) cell.toList()],
  ];

  Future<void> _addCellElement(
    BuildContext context,
    int row,
    int column,
    JournalBlockType type,
  ) async {
    final JournalBlock? element = await _pickBlockOfType(context, type);
    if (element == null) return;
    final List<List<List<JournalBlock>>> cellBlocks = _cellBlocksCopy();
    while (cellBlocks.length <= row) {
      cellBlocks.add([]);
    }
    while (cellBlocks[row].length <= column) {
      cellBlocks[row].add([]);
    }
    cellBlocks[row][column] = [...cellBlocks[row][column], element];
    _emit(_rows, cellBlocks: cellBlocks);
  }

  void _removeCellElement(int row, int column, int index) {
    final List<List<List<JournalBlock>>> cellBlocks = _cellBlocksCopy();
    if (row >= cellBlocks.length || column >= cellBlocks[row].length) return;
    cellBlocks[row][column] = [...cellBlocks[row][column]]..removeAt(index);
    _emit(_rows, cellBlocks: cellBlocks);
  }

  void _setCell(int row, int column, String value) {
    final List<List<String>> rows = _rows
        .map((cells) => cells.toList())
        .toList();
    rows[row][column] = value;
    _emit(rows);
  }

  @override
  Widget build(BuildContext context) {
    final List<List<String>> rows = _rows;
    final int columns = rows.fold<int>(
      0,
      (count, row) => row.length > count ? row.length : count,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.table_chart),
            const SizedBox(width: 8),
            Expanded(
              child: Text(context.tr('Table'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.tr('Header row')),
                Switch(
                  value: block.tableHasHeader,
                  onChanged: enabled
                      ? (value) => _emit(rows, hasHeader: value)
                      : null,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int row = 0; row < rows.length; row++)
                Row(
                  children: [
                    for (int column = 0; column < columns; column++)
                      SizedBox(
                        width: 180,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                key: ValueKey('table-$row-$column'),
                                // Uncontrolled, like the heading text
                                // field's fallback: the key is stable
                                // per cell position, so the typed text
                                // survives the rebuild each keystroke
                                // causes, and initialValue seeds it
                                // from the stored block.
                                initialValue: column < rows[row].length
                                    ? rows[row][column]
                                    : '',
                                decoration: InputDecoration(
                                  hintText: row == 0 && block.tableHasHeader
                                      ? 'Header'
                                      : 'Cell',
                                  border: const OutlineInputBorder(),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                ),
                                enabled: enabled,
                                onChanged: (value) =>
                                    _setCell(row, column, value),
                              ),
                              _TableCellElements(
                                elements:
                                    row < block.tableCellBlocks.length &&
                                        column <
                                            block.tableCellBlocks[row].length
                                    ? block.tableCellBlocks[row][column]
                                    : const [],
                                enabled: enabled,
                                onAdd: (type) =>
                                    _addCellElement(context, row, column, type),
                                onRemove: (index) =>
                                    _removeCellElement(row, column, index),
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
        const SizedBox(height: 8),
        TextFormField(
          key: const ValueKey('table-caption'),
          initialValue: block.blockCaption ?? '',
          decoration: const InputDecoration(
            labelText: 'Caption (optional)',
            border: OutlineInputBorder(),
          ),
          enabled: enabled,
          onChanged: (value) => onChanged(
            JournalBlock.table(
              rows,
              hasHeader: block.tableHasHeader,
              caption: value.trim().isEmpty ? null : value.trim(),
              cellSpans: block.tableCellSpans,
              cellBlocks: block.tableCellBlocks,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: enabled
                  ? () => _emit([...rows, List.filled(columns, '')])
                  : null,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add row')),
            ),
            TextButton.icon(
              onPressed: enabled
                  ? () => _emit([
                      for (final List<String> row in rows) [...row, ''],
                    ])
                  : null,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add column')),
            ),
          ],
        ),
      ],
    );
  }
}

/// The element blocks inside one table cell (§143): a compact
/// row per element (icon + label + remove) and an Add element
/// menu with every block kind a cell can carry — everything
/// except plain text (the cell field itself) and nested
/// tables.
class _TableCellElements extends StatelessWidget {
  const _TableCellElements({
    required this.elements,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
  });

  final List<JournalBlock> elements;
  final bool enabled;
  final ValueChanged<JournalBlockType> onAdd;
  final ValueChanged<int> onRemove;

  static const List<JournalBlockType> _kinds = [
    JournalBlockType.heading,
    JournalBlockType.image,
    JournalBlockType.grid,
    JournalBlockType.character,
    JournalBlockType.post,
    JournalBlockType.reference,
    JournalBlockType.context,
    JournalBlockType.folder,
    JournalBlockType.comic,
    JournalBlockType.material,
    JournalBlockType.template,
    JournalBlockType.work,
    JournalBlockType.manual,
    JournalBlockType.link,
    JournalBlockType.video,
    JournalBlockType.music,
    JournalBlockType.file,
  ];

  Future<String> _label(BuildContext context, JournalBlock element) async {
    return switch (element.type) {
      JournalBlockType.character => _characterName(
        context,
        element.characterId,
      ),
      JournalBlockType.reference => _referenceTitle(
        context,
        element.referenceId,
      ),
      JournalBlockType.context => _loreTitle(context, element.loreEntryId),
      JournalBlockType.folder => _folderTitle(element.folderId),
      JournalBlockType.comic => _comicTitle(element.comicId),
      JournalBlockType.material ||
      JournalBlockType.template ||
      JournalBlockType.work ||
      JournalBlockType.manual => _creatorItemTitle(context, element),
      JournalBlockType.image => Future.value(_blockFileName(element)),
      JournalBlockType.post => Future.value(element.postUrl ?? 'Post'),
      JournalBlockType.link => Future.value(
        element.linkTitle ?? element.linkUrl ?? 'Link',
      ),
      JournalBlockType.video => Future.value(element.videoUrl ?? 'Video'),
      JournalBlockType.music => Future.value(
        element.musicTitle ?? element.videoUrl ?? 'Music',
      ),
      JournalBlockType.file => Future.value(element.fileTitle),
      JournalBlockType.heading ||
      JournalBlockType.text => Future.value(element.text),
      JournalBlockType.grid => Future.value(
        '${element.gridImages.length} images',
      ),
      JournalBlockType.table => Future.value('Table'),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < elements.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Icon(_blockIcon(elements[i].type), size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: FutureBuilder<String>(
                    future: _label(context, elements[i]),
                    builder: (context, snapshot) => Text(
                      snapshot.data ?? elements[i].type.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: context.tr('Remove element'),
                  visualDensity: VisualDensity.compact,
                  onPressed: enabled ? () => onRemove(i) : null,
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<JournalBlockType>(
            enabled: enabled,
            tooltip: context.tr('Add element to cell'),
            onSelected: onAdd,
            itemBuilder: (context) => [
              for (final JournalBlockType type in _kinds)
                PopupMenuItem<JournalBlockType>(
                  value: type,
                  child: ListTile(
                    leading: Icon(_blockIcon(type)),
                    title: Text('Add ${type.label}'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
            ],
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add, size: 18),
                  SizedBox(width: 4),
                  Flexible(
                    child: Text(context.tr('Add element'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The file name under an image block's preview: a stored local
/// file's name without the timestamp prefix the store adds
/// (`<timestamp>_<original>`), or the last URL segment for a
/// remote image or post link.
String _blockFileName(JournalBlock block) {
  if (block.imageKind == 'file') {
    return _storedDisplayName(block.imageValue);
  }
  final List<String> segments =
      Uri.tryParse(block.imageValue)?.pathSegments ?? const [];
  return segments.isNotEmpty ? segments.last : block.imageValue;
}

/// The display name of a stored local file: the store prefixes
/// every file name with a microsecond timestamp
/// (`<timestamp>_<original>`), which is an implementation detail
/// — the tile shows the original name.
String _storedDisplayName(String stored) =>
    stored.replaceFirst(RegExp(r'^\d+_'), '');

/// The preview of an image block in the editor: the local file
/// from the notes folder, the remote image, or the post link's
/// resolved tile — the same rendering the saved journal shows
/// (see [BlockListView]), so what the editor shows is what the
/// journal shows.
class _ImageBlockPreview extends StatelessWidget {
  const _ImageBlockPreview({required this.block});

  final JournalBlock block;

  @override
  Widget build(BuildContext context) {
    final String value = block.imageValue;
    final Widget media;
    switch (block.imageKind) {
      case 'file':
        media = FutureBuilder<File?>(
          future: StudioRepository(
            database: context.read<AppStorage>().sqlite,
          ).localBlockImageFile(value),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: HexagonalLoadingIndicator());
            }
            final File? file = snapshot.data;
            if (file == null) return _placeholder(context);
            return InkWell(
              onTap: () => openMediaViewer(
                context,
                file: file,
                caption: block.imageCaption,
                title: context.tr('Image'),
              ),
              child: Image.file(
                file,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    _placeholder(context),
              ),
            );
          },
        );
      case 'post':
        media = ResolvedPostGridTile(url: value);
      case 'url':
      default:
        // A post link stored as a plain URL still resolves to
        // the post's image — an HTML post page can never render
        // as an image.
        if (!isDirectImageUrl(value) &&
            parseCharacterPublicationLink(value) != null) {
          media = ResolvedPostGridTile(url: value);
        } else {
          media = InkWell(
            onTap: () => openMediaViewer(
              context,
              imageUrl: value,
              caption: block.imageCaption,
              referer: block.imageReferer,
              title: context.tr('Image'),
            ),
            child: CachedNetworkImage(
              imageUrl: value,
              httpHeaders: mediaHttpHeaders(value, referer: block.imageReferer),
              cacheManager: context.read<BaseCacheManager>(),
              fit: BoxFit.cover,
              placeholder: (context, url) =>
                  const Center(child: HexagonalLoadingIndicator()),
              errorWidget: (context, url, error) => _placeholder(context),
            ),
          );
        }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: media,
      ),
    );
  }

  Widget _placeholder(BuildContext context) =>
      const Center(child: Icon(Icons.image_not_supported, size: 48));
}

/// Editor for a video or music block (§143): source (URL, post
/// link or stored file), title (music), caption and the hover
/// cover — configurable through the shared cover field (file /
/// image URL / post link) or detected from the post/page.
/// Tap the preview to open the shared media viewer.
class _VideoBlockEditor extends StatefulWidget {
  const _VideoBlockEditor({
    required this.block,
    required this.enabled,
    required this.onChanged,
    this.music = false,
  });

  final JournalBlock block;
  final bool enabled;
  final ValueChanged<JournalBlock> onChanged;
  final bool music;

  @override
  State<_VideoBlockEditor> createState() => _VideoBlockEditorState();
}

class _VideoBlockEditorState extends State<_VideoBlockEditor> {
  late final TextEditingController _urlController = TextEditingController(
    text: widget.block.videoUrl ?? '',
  );
  late final TextEditingController _titleController = TextEditingController(
    text: widget.block.musicTitle ?? '',
  );
  late final TextEditingController _captionController = TextEditingController(
    text: widget.block.videoCaption ?? '',
  );
  late String _kind = widget.block.mediaKind;
  late NoteImage? _poster = widget.block.videoPoster == null
      ? null
      : NoteImage(
          kind: widget.block.mediaPosterKind,
          value: widget.block.videoPoster!,
        );
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    _captionController.dispose();
    super.dispose();
  }

  void _emit() {
    final String url = _urlController.text.trim();
    final String? caption = _captionController.text.trim().isEmpty
        ? null
        : _captionController.text.trim();
    widget.onChanged(
      widget.music
          ? JournalBlock.music(
              url: url,
              kind: _kind,
              title: _titleController.text.trim().isEmpty
                  ? null
                  : _titleController.text.trim(),
              poster: _poster?.value,
              posterKind: _poster?.kind,
              caption: caption,
              referer: widget.block.videoReferer,
            )
          : JournalBlock.video(
              url: url,
              kind: _kind,
              poster: _poster?.value,
              posterKind: _poster?.kind,
              caption: caption,
              referer: widget.block.videoReferer,
            ),
    );
  }

  Future<void> _pickFile() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: widget.music ? 'Pick a music file' : 'Pick a video file',
        type: FileType.custom,
        allowedExtensions: widget.music
            ? const ['mp3', 'm4a', 'aac', 'ogg', 'opus', 'wav', 'flac']
            : const ['mp4', 'webm', 'mov', 'm4v', 'mkv'],
        withData: true,
      );
    } on Object catch (e) {
      if (mounted) setState(() => _error = 'Could not pick a file: $e');
      return;
    }
    final PlatformFile? picked = result?.files.firstOrNull;
    if (picked == null || !mounted) return;
    try {
      final StudioRepository repository = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final String storedName;
      if (picked.bytes != null) {
        storedName = await repository.storeLocalNotesFileBytes(
          picked.bytes!,
          picked.name,
        );
      } else if (picked.path != null) {
        storedName = await repository.storeLocalNotesFile(
          File(picked.path!),
          picked.name,
        );
      } else {
        return;
      }
      if (!mounted) return;
      setState(() {
        _kind = 'file';
        _urlController.text = storedName;
        if (_titleController.text.trim().isEmpty) {
          _titleController.text = picked.name;
        }
        _error = null;
      });
      _emit();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = 'Could not pick a file: $e');
    }
  }

  /// Detects the hover cover from the source itself (§143): a
  /// post link resolves to the post's image, a YouTube page to
  /// its thumbnail. A local file's embedded cover cannot be
  /// extracted (no metadata reader in the app) — the cover
  /// field above configures it manually.
  Future<void> _detectCover() async {
    final String url = _urlController.text.trim();
    if (url.isEmpty) return;
    if (_kind == 'post' || parseCharacterPublicationLink(url) != null) {
      setState(() {
        _poster = NoteImage.post(url);
        _error = null;
      });
      _emit();
      return;
    }
    final String? youtube = youtubeThumbnailUrl(url);
    if (youtube != null) {
      setState(() {
        _poster = NoteImage.url(youtube);
        _error = null;
      });
      _emit();
      return;
    }
    setState(
      () => _error =
          'No cover could be detected from this source; '
          'pick one above.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final String url = widget.block.videoUrl ?? '';
    final NoteImage? poster = _poster;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(widget.music ? Icons.music_note : Icons.videocam),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.music ? 'Music' : 'Video',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: widget.music ? 1 : 16 / 9,
          child: InkWell(
            onTap: url.isEmpty
                ? null
                : () => openMediaBlock(context, widget.block),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (poster != null)
                  CoverImage(image: poster, interactive: false)
                else if (_kind == 'post' && url.isNotEmpty)
                  CoverImage(image: NoteImage.post(url), interactive: false)
                else if (youtubeThumbnailUrl(url) != null)
                  CoverImage(
                    image: NoteImage.url(youtubeThumbnailUrl(url)!),
                    interactive: false,
                  )
                else
                  ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: Icon(
                      widget.music ? Icons.music_note : Icons.video_library,
                      size: 48,
                    ),
                  ),
                const Center(
                  child: CircleAvatar(child: Icon(Icons.play_arrow)),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 8),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'url', label: Text('URL')),
            ButtonSegment(value: 'post', label: Text(context.tr('Post link'))),
            ButtonSegment(value: 'file', label: Text(context.tr('File'))),
          ],
          selected: {_kind},
          onSelectionChanged: widget.enabled
              ? (selection) {
                  setState(() => _kind = selection.single);
                  _emit();
                }
              : null,
        ),
        const SizedBox(height: 8),
        if (_kind == 'file')
          FilledButton.tonalIcon(
            onPressed: widget.enabled ? _pickFile : null,
            icon: const Icon(Icons.upload_file),
            label: Text(
              _urlController.text.trim().isEmpty
                  ? 'Pick a file'
                  : _storedDisplayName(_urlController.text.trim()),
            ),
          )
        else
          TextField(
            controller: _urlController,
            decoration: InputDecoration(
              labelText: _kind == 'post'
                  ? 'Post link *'
                  : widget.music
                  ? 'Music URL *'
                  : 'Video URL *',
              border: const OutlineInputBorder(),
            ),
            keyboardType: TextInputType.url,
            enabled: widget.enabled,
            onChanged: (_) => _emit(),
          ),
        if (widget.music) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'Title (optional)',
              border: OutlineInputBorder(),
            ),
            enabled: widget.enabled,
            onChanged: (_) => _emit(),
          ),
        ],
        const SizedBox(height: 8),
        CoverImageField(
          cover: _poster,
          enabled: widget.enabled,
          onChanged: (cover) {
            setState(() => _poster = cover);
            _emit();
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: widget.enabled ? _detectCover : null,
          icon: const Icon(Icons.auto_awesome),
          label: Text(context.tr('Detect cover from source')),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _captionController,
          decoration: const InputDecoration(
            labelText: 'Caption (optional)',
            border: OutlineInputBorder(),
          ),
          enabled: widget.enabled,
          onChanged: (_) => _emit(),
        ),
      ],
    );
  }
}

/// The YouTube thumbnail of a watch/shorts/youtu.be page, or
/// null — the detectable hover cover of a YouTube URL (§143).
String? youtubeThumbnailUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  String? id;
  if (uri.host == 'youtu.be' && uri.pathSegments.isNotEmpty) {
    id = uri.pathSegments.first;
  } else if (uri.host.endsWith('youtube.com')) {
    id = uri.queryParameters['v'];
    if ((id == null || id.isEmpty) && uri.pathSegments.length >= 2) {
      if (uri.pathSegments.first == 'shorts' ||
          uri.pathSegments.first == 'embed') {
        id = uri.pathSegments[1];
      }
    }
  }
  if (id == null || id.isEmpty) return null;
  return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
}

/// Opens a video/music block in the shared viewer (§143): a
/// stored file by its local path, a post link resolved in the
/// app, anything else as a direct media URL.
Future<void> openMediaBlock(BuildContext context, JournalBlock block) async {
  final String url = block.videoUrl ?? '';
  if (url.isEmpty) return;
  final bool music = block.type == JournalBlockType.music;
  if (block.mediaKind == 'file') {
    final File? file = await StudioRepository(
      database: context.read<AppStorage>().sqlite,
    ).localNotesFile(url);
    if (file == null || !context.mounted) return;
    await openMediaViewer(
      context,
      file: file,
      posterUrl: block.mediaPosterKind == 'url' ? block.videoPoster : null,
      caption: block.videoCaption,
      title: block.musicTitle ?? (music ? 'Music' : 'Video'),
    );
    return;
  }
  if (block.mediaKind == 'post' || parseCharacterPublicationLink(url) != null) {
    await openInlineLink(context, url);
    return;
  }
  await openMediaViewer(
    context,
    videoUrl: music ? null : url,
    audioUrl: music ? url : null,
    posterUrl: block.mediaPosterKind == 'url' ? block.videoPoster : null,
    caption: block.videoCaption,
    referer: block.videoReferer,
    title: block.musicTitle ?? (music ? 'Music' : 'Video'),
  );
}

Future<JournalBlock?> _showAddVideoDialog(
  BuildContext context, {
  bool music = false,
}) {
  return showDialog<JournalBlock>(
    context: context,
    builder: (context) => _AddVideoDialog(music: music),
  );
}

class _AddVideoDialog extends StatefulWidget {
  const _AddVideoDialog({this.music = false});

  final bool music;

  @override
  State<_AddVideoDialog> createState() => _AddVideoDialogState();
}

class _AddVideoDialogState extends State<_AddVideoDialog> {
  JournalBlock _block = JournalBlock.video(url: '');

  @override
  void initState() {
    super.initState();
    _block = widget.music
        ? JournalBlock.music(url: '')
        : JournalBlock.video(url: '');
  }

  @override
  Widget build(BuildContext context) {
    final bool ready = (_block.videoUrl ?? '').trim().isNotEmpty;
    return AlertDialog(
      title: Text(widget.music ? 'Add music' : 'Add video'),
      content: SingleChildScrollView(
        child: _VideoBlockEditor(
          block: _block,
          enabled: true,
          music: widget.music,
          onChanged: (block) => setState(() => _block = block),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: ready ? () => Navigator.of(context).pop(_block) : null,
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}

/// Editor view of a folder / comic / Creator-item block
/// (§164): its cover large like an image block (not just an
/// icon + title), plus an editable caption.
class _CoverLinkedBlockEditor extends StatefulWidget {
  const _CoverLinkedBlockEditor({
    required this.label,
    required this.icon,
    required this.block,
    required this.enabled,
    required this.titleFuture,
    required this.coverFuture,
    required this.onCaptionChanged,
    this.onPreviewTap,
  });

  final String label;
  final IconData icon;
  final JournalBlock block;
  final bool enabled;
  final Future<String> titleFuture;
  final Future<Widget?> coverFuture;
  final ValueChanged<String> onCaptionChanged;

  /// Opens the linked element itself (§166), like tapping its
  /// card when reading.
  final VoidCallback? onPreviewTap;

  @override
  State<_CoverLinkedBlockEditor> createState() =>
      _CoverLinkedBlockEditorState();
}

class _CoverLinkedBlockEditorState extends State<_CoverLinkedBlockEditor> {
  late final TextEditingController _captionController = TextEditingController(
    text: widget.block.blockCaption ?? '',
  );

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(widget.icon),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.label,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  FutureBuilder<String>(
                    future: widget.titleFuture,
                    builder: (context, snapshot) => Text(
                      snapshot.data ?? '…',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        FutureBuilder<Widget?>(
          future: widget.coverFuture,
          builder: (context, snapshot) {
            final Widget? cover = snapshot.data;
            if (cover == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: widget.onPreviewTap == null
                    ? cover
                    : InkWell(onTap: widget.onPreviewTap, child: cover),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _captionController,
          decoration: const InputDecoration(
            labelText: 'Caption (optional)',
            border: OutlineInputBorder(),
          ),
          enabled: widget.enabled,
          onChanged: widget.onCaptionChanged,
        ),
      ],
    );
  }
}

/// Real preview covers for the linked blocks that used to show
/// only an icon + title in the editor (§166).
Future<Widget?> _characterCover(BuildContext context, int? id) async {
  if (id == null) return null;
  final CharacterRepository repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final StudioCharacter? character = await repository.get(id);
  final CharacterImage? image = character?.images.firstOrNull;
  return image == null
      ? null
      : CharacterImageView(repository: repository, image: image);
}

Future<Widget?> _referenceCover(BuildContext context, int? id) async {
  if (id == null) return null;
  final StudioRepository repository = _repoOf(context);
  final StudioReference? reference = await repository.getReference(id);
  if (reference == null || reference.path.trim().isEmpty) return null;
  switch (reference.kind) {
    case StudioReferenceKind.file:
      final File? file = await repository.localReferenceFile(reference.path);
      return file == null ? null : Image.file(file, fit: BoxFit.cover);
    case StudioReferenceKind.url:
      return CoverImage(
        image: NoteImage.url(reference.path),
        interactive: false,
      );
    case StudioReferenceKind.link:
    case StudioReferenceKind.video:
      if (parseCharacterPublicationLink(reference.path) != null) {
        return CoverImage(
          image: NoteImage.post(reference.path),
          interactive: false,
        );
      }
      final String? thumb = reference.thumbnailPath;
      return thumb == null || thumb.isEmpty
          ? null
          : CoverImage(image: NoteImage.url(thumb), interactive: false);
  }
}

Future<Widget?> _loreCover(BuildContext context, int? id) async {
  if (id == null) return null;
  final LoreEntry? entry = await _repoOf(context).getLoreEntry(id);
  final String? url = entry?.coverImageUrl;
  return url == null
      ? null
      : CoverImage(image: NoteImage.url(url), interactive: false);
}

/// Opens a Creator-item block's element (§166), the same
/// destinations as its card when reading.
Future<void> _openCreatorItem(BuildContext context, JournalBlock block) async {
  final int? id = block.creatorItemId;
  if (id == null) return;
  final StudioRepository repository = _repoOf(context);
  switch (block.type) {
    case JournalBlockType.material:
      final StudioMaterial? material = await repository.getMaterial(id);
      if (material == null || !context.mounted) return;
      await showMaterialEditDialog(context, material: material);
    case JournalBlockType.template:
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const CustomRequestsPage()));
    case JournalBlockType.work:
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => WorkDetailPage(workId: id)));
    case JournalBlockType.manual:
      final ManualPublishedWork? manual = await repository.getManualPublished(
        id,
      );
      if (manual == null || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              CreatorManualDetailPage(entry: manual, repository: repository),
        ),
      );
    default:
      return;
  }
}

/// Editor view of an attached-file block (§166): preview row
/// (tap opens it externally, like reading) plus caption.
class _FileBlockEditor extends StatefulWidget {
  const _FileBlockEditor({
    required this.block,
    required this.enabled,
    required this.onCaptionChanged,
  });

  final JournalBlock block;
  final bool enabled;
  final ValueChanged<String> onCaptionChanged;

  @override
  State<_FileBlockEditor> createState() => _FileBlockEditorState();
}

class _FileBlockEditorState extends State<_FileBlockEditor> {
  late final TextEditingController _captionController = TextEditingController(
    text: widget.block.blockCaption ?? '',
  );

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: const Icon(Icons.attach_file),
          title: Text(widget.block.fileTitle),
          subtitle: Text(context.tr('Attached file — opens externally')),
          contentPadding: EdgeInsets.zero,
          onTap: () => openStoredBook(context, widget.block.fileStoredName),
        ),
        TextField(
          controller: _captionController,
          decoration: const InputDecoration(
            labelText: 'Caption (optional)',
            border: OutlineInputBorder(),
          ),
          enabled: widget.enabled,
          onChanged: widget.onCaptionChanged,
        ),
      ],
    );
  }
}

Future<Widget?> _folderCover(String? id) async {
  if (id == null) return null;
  final SectionFolder? folder = await SectionFoldersStore.byId(id);
  final NoteImage? cover = folder?.cover;
  return cover == null ? null : CoverImage(image: cover, interactive: false);
}

Future<Widget?> _comicCover(String? id) async {
  if (id == null) return null;
  final CreatorComic? comic = (await CreatorComicsStore.all())
      .where((candidate) => candidate.id == id)
      .firstOrNull;
  final NoteImage? cover = comic?.cover;
  return cover == null ? null : CoverImage(image: cover, interactive: false);
}

StudioRepository _repoOf(BuildContext context) =>
    StudioRepository(database: context.read<AppStorage>().sqlite);

/// Title of a Creator-item block (§164), naming its category.
Future<String> _creatorItemTitle(
  BuildContext context,
  JournalBlock block,
) async {
  final int? id = block.creatorItemId;
  if (id == null) return block.type.label;
  final StudioRepository repository = _repoOf(context);
  return switch (block.type) {
    JournalBlockType.material => () async {
      final StudioMaterial? material = await repository.getMaterial(id);
      if (material == null) return 'Material';
      return material.category.isEmpty
          ? material.name
          : '${material.category}: ${material.name}';
    }(),
    JournalBlockType.template => () async {
      final StudioTemplate? template = await repository.getTemplate(id);
      return template?.name ?? 'Custom Template';
    }(),
    JournalBlockType.work => () async {
      final StudioWork? work = await repository.getWork(id);
      return work == null
          ? 'Request / Project'
          : '${work.kind.label}: ${work.title}';
    }(),
    JournalBlockType.manual => () async {
      final ManualPublishedWork? manual = await repository.getManualPublished(
        id,
      );
      return manual == null
          ? 'Published work'
          : '${manual.kind.label}: ${manual.title}';
    }(),
    _ => Future.value(block.type.label),
  };
}

/// Cover of a Creator-item block (§164): material/template main
/// image, published-work cover/thumbnail/post/local file;
/// requests/projects have no cover image.
Future<Widget?> _creatorItemCover(
  BuildContext context,
  JournalBlock block,
) async {
  final int? id = block.creatorItemId;
  if (id == null) return null;
  final StudioRepository repository = _repoOf(context);
  switch (block.type) {
    case JournalBlockType.material:
      final StudioMaterial? material = await repository.getMaterial(id);
      final CharacterImage? image = material?.mainImage;
      return image == null
          ? null
          : MaterialImageView(image: image, repository: repository);
    case JournalBlockType.template:
      final StudioTemplate? template = await repository.getTemplate(id);
      final CharacterImage? image = template?.mainImage;
      return image == null
          ? null
          : TemplateImageView(image: image, repository: repository);
    case JournalBlockType.manual:
      final ManualPublishedWork? manual = await repository.getManualPublished(
        id,
      );
      if (manual == null) return null;
      if (manual.cover != null) {
        return CoverImage(image: manual.cover!, interactive: false);
      }
      if (manual.thumbnailUrl != null && manual.thumbnailUrl!.isNotEmpty) {
        return CoverImage(
          image: NoteImage.url(manual.thumbnailUrl!),
          interactive: false,
        );
      }
      if (manual.url.isNotEmpty) {
        return CoverImage(
          image: NoteImage.post(manual.url),
          interactive: false,
        );
      }
      if (manual.localFile != null) {
        final File? file = await repository.localManualFile(manual.localFile!);
        return file == null ? null : Image.file(file, fit: BoxFit.cover);
      }
      return null;
    default:
      return null;
  }
}

/// Picks a Creator item for a §164 block: materials, custom
/// templates, requests/projects, or published works (artworks,
/// commissions, YCH, fan art, art trades, custom categories).
Future<int?> _showCreatorItemPickerDialog(
  BuildContext context,
  JournalBlockType type,
) async {
  final StudioRepository repository = _repoOf(context);
  switch (type) {
    case JournalBlockType.material:
      final List<StudioMaterial> items = await repository.allMaterials();
      if (!context.mounted) return null;
      return showDialog<int>(
        context: context,
        builder: (context) => _PickerDialog<StudioMaterial>(
          title: context.tr('Pick a material'),
          items: items,
          label: (item) => item.name,
          subtitle: (item) => item.category,
          leading: (item) => item.mainImage == null
              ? const Icon(Icons.inventory_2_outlined)
              : SizedBox(
                  width: 48,
                  height: 48,
                  child: MaterialImageView(
                    image: item.mainImage!,
                    repository: repository,
                  ),
                ),
        ),
      );
    case JournalBlockType.template:
      final List<StudioTemplate> items = await repository.allTemplates();
      if (!context.mounted) return null;
      return showDialog<int>(
        context: context,
        builder: (context) => _PickerDialog<StudioTemplate>(
          title: context.tr('Pick a custom template'),
          items: items,
          label: (item) => item.name,
          subtitle: (item) => item.type.label,
          leading: (item) => item.mainImage == null
              ? const Icon(Icons.description_outlined)
              : SizedBox(
                  width: 48,
                  height: 48,
                  child: TemplateImageView(
                    image: item.mainImage!,
                    repository: repository,
                  ),
                ),
        ),
      );
    case JournalBlockType.work:
      final List<StudioWork> items = await repository.allWorks();
      if (!context.mounted) return null;
      return showDialog<int>(
        context: context,
        builder: (context) => _PickerDialog<StudioWork>(
          title: context.tr('Pick a request or project'),
          items: items,
          label: (item) => item.title,
          subtitle: (item) => '${item.kind.label} · ${item.status.label}',
        ),
      );
    case JournalBlockType.manual:
      final List<ManualPublishedWork> items = await repository
          .allManualPublished();
      if (!context.mounted) return null;
      return showDialog<int>(
        context: context,
        builder: (context) => _PickerDialog<ManualPublishedWork>(
          title: context.tr('Pick a published work'),
          items: items,
          label: (item) => item.title,
          subtitle: (item) => item.kind.label,
        ),
      );
    default:
      return null;
  }
}

/// Picks a character from the local gallery (searchable list).
Future<int?> _showCharacterPickerDialog(BuildContext context) async {
  final CharacterRepository repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final List<StudioCharacter> characters = await repository.all();
  if (!context.mounted) return null;
  return showDialog<int>(
    context: context,
    builder: (context) => _PickerDialog<StudioCharacter>(
      title: context.tr('Pick a character'),
      items: characters,
      label: (character) => character.name,
      subtitle: (character) => characterPickerSubtitle(character),
      leading: (character) =>
          CharacterAvatar(character: character, repository: repository),
    ),
  );
}

/// Picks a studio reference (searchable list).
Future<int?> _showReferencePickerDialog(BuildContext context) async {
  final List<StudioReference> references = await StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).allReferences();
  if (!context.mounted) return null;
  return showDialog<int>(
    context: context,
    builder: (context) => _PickerDialog<StudioReference>(
      title: context.tr('Pick a reference'),
      items: references,
      label: (reference) => reference.title,
      subtitle: (reference) => reference.note,
    ),
  );
}

/// Picks a Lore/Wiki entry for a Context block (searchable list).
Future<String> _folderTitle(String? id) async {
  if (id == null) return 'Folder';
  final SectionFolder? folder = await SectionFoldersStore.byId(id);
  return folder?.title ?? 'Folder';
}

Future<SectionFolder?> _showFolderPickerDialog(BuildContext context) async {
  final List<SectionFolder> folders = await SectionFoldersStore.all();
  if (!context.mounted) return null;
  if (folders.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.tr('No folders yet. Create one in References, Materials, Characters, Stories or Lore / Wiki.'),
        ),
      ),
    );
    return null;
  }
  return showDialog<SectionFolder>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(context.tr('Link folder')),
      children: [
        for (final SectionFolder folder in folders)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, folder),
            child: Text('${folder.title} · ${folder.section}'),
          ),
      ],
    ),
  );
}

Future<String> _comicTitle(String? id) async {
  if (id == null) return 'Comic';
  final List<CreatorComic> comics = await CreatorComicsStore.all();
  return comics.where((comic) => comic.id == id).firstOrNull?.title ?? 'Comic';
}

/// Picks a Creator or Fiction comic for a Comic block (§142):
/// both scopes in one list, each row naming its scope so the
/// two Comics sections never blur together.
Future<CreatorComic?> _showComicPickerDialog(BuildContext context) async {
  final List<CreatorComic> comics = await CreatorComicsStore.all();
  if (!context.mounted) return null;
  if (comics.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.tr('No comics yet. Create one in Creator Comics or Fiction Comics first.'),
        ),
      ),
    );
    return null;
  }
  return showDialog<CreatorComic>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(context.tr('Link comic')),
      children: [
        for (final CreatorComic comic in comics)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, comic),
            child: Text(
              '${comic.title} · '
              '${comic.scope == 'fiction' ? 'Fiction' : 'Creator'}',
            ),
          ),
      ],
    ),
  );
}

Future<int?> _showLorePickerDialog(BuildContext context) async {
  // §142: a journal puts wikis by importing a new one
  // (search/paste) or adding a link, not only the entries
  // already imported in Fiction.
  final String? choice = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(context.tr('Add Context — Lore / Wiki')),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('import'),
          child: ListTile(
            leading: Icon(Icons.download),
            title: Text(context.tr('Import new wiki')),
            subtitle: Text(context.tr('Search the Feeds / Gallery wikis or paste a link')),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('link'),
          child: ListTile(
            leading: Icon(Icons.link),
            title: Text(context.tr('Add wiki link')),
            subtitle: Text(context.tr('Title and URL of an external wiki')),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('existing'),
          child: ListTile(
            leading: Icon(Icons.menu_book),
            title: Text(context.tr('Pick existing entry')),
          ),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;
  if (choice == 'import' || choice == 'link') {
    final LoreEntry? entry = await showWikiImportOrLink(context, mode: choice);
    return entry?.id;
  }
  final List<LoreEntry> entries = await StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).allLoreEntries();
  if (!context.mounted) return null;
  return showDialog<int>(
    context: context,
    builder: (context) => _PickerDialog<LoreEntry>(
      title: context.tr('Pick a lore entry'),
      items: entries,
      label: (entry) => entry.title,
      subtitle: (entry) => entry.source.label,
    ),
  );
}

/// A searchable single-pick list dialog. Returns the picked
/// item's id, or null when cancelled. Items must carry a
/// non-null id.
class _PickerDialog<T> extends StatefulWidget {
  const _PickerDialog({
    required this.title,
    required this.items,
    required this.label,
    required this.subtitle,
    this.leading,
  });

  final String title;

  final List<T> items;

  final String Function(T item) label;

  final String Function(T item) subtitle;

  /// The row's leading widget, when an item carries one — the
  /// character picker shows the contact-style [CharacterAvatar]
  /// here; the reference and lore pickers pass none.
  final Widget Function(T item)? leading;

  @override
  State<_PickerDialog<T>> createState() => _PickerDialogState<T>();
}

class _PickerDialogState<T> extends State<_PickerDialog<T>> {
  String _query = '';

  int? _idOf(T item) {
    final Object? value = (item as dynamic).id as Object?;
    return value is int ? value : null;
  }

  @override
  Widget build(BuildContext context) {
    final String query = _query.trim().toLowerCase();
    final List<T> filtered = widget.items.where((item) {
      if (query.isEmpty) return true;
      final String haystack = [
        widget.label(item),
        widget.subtitle(item),
      ].join(' ').toLowerCase();
      return query
          .split(RegExp(r'\s+'))
          .every((word) => haystack.contains(word));
    }).toList();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: context.tr('Search'),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: filtered.isEmpty
                  ? Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(context.tr('Nothing here yet.')),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final T item = filtered[index];
                        final Widget Function(T item)? leading = widget.leading;
                        return ListTile(
                          leading: leading?.call(item),
                          title: Text(widget.label(item)),
                          subtitle: Text(widget.subtitle(item)),
                          onTap: () => Navigator.of(context).pop(_idOf(item)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    );
  }
}

/// Adds an image block: a direct image URL, or a post link
/// (resolved to its image by the renderer when it opens).
Future<JournalBlock?> _showAddImageDialog(BuildContext context) {
  return showDialog<JournalBlock>(
    context: context,
    builder: (context) => const _AddImageDialog(),
  );
}

/// The Add-image dialog, owning its own controllers: a dialog
/// must dispose its controllers when its own subtree is
/// disposed, not right after `showDialog` returns — the route
/// still animates out then, its TextFields still mounted, and
/// using a disposed controller throws (and derails the
/// deactivation of the route's focus scope).
class _AddImageDialog extends StatefulWidget {
  const _AddImageDialog();

  @override
  State<_AddImageDialog> createState() => _AddImageDialogState();
}

class _AddImageDialogState extends State<_AddImageDialog> {
  final TextEditingController _urlController = TextEditingController();

  final TextEditingController _captionController = TextEditingController();

  String _kind = 'url';

  String? _error;

  bool _picking = false;

  @override
  void dispose() {
    _urlController.dispose();
    _captionController.dispose();
    super.dispose();
  }

  /// Picks a local image file, stores it in the notes folder
  /// and returns it as a file-kind block — same bytes fallback
  /// as the manual add (Android content URIs can come back
  /// with no path, only bytes).
  Future<void> _pickFile() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick an image for this block',
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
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
      _picking = true;
      _error = null;
    });
    try {
      final PlatformFile file = picked.first;
      final StudioRepository repository = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final String stored;
      // The bytes are the reliable copy: a path from the picker
      // can point at a file that is already gone (Android
      // content URIs resolve through a cache the system may
      // clean).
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
      Navigator.of(context).pop(
        JournalBlock.image(
          kind: 'file',
          value: stored,
          caption: _captionController.text.trim().isEmpty
              ? null
              : _captionController.text.trim(),
        ),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = 'Could not pick a file: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add image')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'url', label: Text(context.tr('Image URL'))),
              ButtonSegment(value: 'post', label: Text(context.tr('Post link'))),
              ButtonSegment(value: 'file', label: Text(context.tr('File'))),
            ],
            selected: {_kind},
            onSelectionChanged: (selection) =>
                setState(() => _kind = selection.single),
          ),
          const SizedBox(height: 16),
          if (_kind == 'file') ...[
            FilledButton.icon(
              onPressed: _picking ? null : _pickFile,
              icon: const Icon(Icons.upload_file),
              label: Text(_picking ? 'Storing…' : 'Pick a file'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ] else
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: _kind == 'post' ? 'Post link *' : 'Image URL *',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
              keyboardType: TextInputType.url,
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _captionController,
            decoration: const InputDecoration(
              labelText: 'Caption (optional)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        if (_kind != 'file')
          FilledButton(
            onPressed: () {
              final String value = _urlController.text.trim();
              if (value.isEmpty) {
                setState(
                  () => _error = _kind == 'post'
                      ? 'Paste the post link.'
                      : 'Paste the image URL.',
                );
                return;
              }
              Navigator.of(context).pop(
                JournalBlock.image(
                  kind: _kind,
                  value: value,
                  caption: _captionController.text.trim().isEmpty
                      ? null
                      : _captionController.text.trim(),
                ),
              );
            },
            child: Text(context.tr('Add')),
          ),
      ],
    );
  }
}

/// Adds a post block: the gallery post link, pasted as a URL.
/// The Add-heading dialog: the heading text and its level
/// (H1–H6, default H2 — the same levels a wiki article
/// carries).
Future<JournalBlock?> _showAddHeadingDialog(BuildContext context) {
  return showDialog<JournalBlock>(
    context: context,
    builder: (context) => const _AddHeadingDialog(),
  );
}

class _AddHeadingDialog extends StatefulWidget {
  const _AddHeadingDialog();

  @override
  State<_AddHeadingDialog> createState() => _AddHeadingDialogState();
}

class _AddHeadingDialogState extends State<_AddHeadingDialog> {
  final TextEditingController _textController = TextEditingController();

  int _level = 2;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add heading')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _textController,
            decoration: const InputDecoration(
              labelText: 'Heading text',
              border: OutlineInputBorder(),
            ),
            autofocus: true,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _level,
            decoration: const InputDecoration(
              labelText: 'Level',
              border: OutlineInputBorder(),
            ),
            items: [
              for (int level = 1; level <= 6; level++)
                DropdownMenuItem<int>(
                  value: level,
                  child: Text('Heading $level'),
                ),
            ],
            onChanged: (level) {
              if (level != null) setState(() => _level = level);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            JournalBlock.heading(_textController.text.trim(), level: _level),
          ),
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}

/// The Add-table dialog: rows and columns (1–10 each), then an
/// empty table the editor fills in cell by cell — the first row
/// is the header.
Future<JournalBlock?> _showAddTableDialog(BuildContext context) {
  return showDialog<JournalBlock>(
    context: context,
    builder: (context) => const _AddTableDialog(),
  );
}

class _AddTableDialog extends StatefulWidget {
  const _AddTableDialog();

  @override
  State<_AddTableDialog> createState() => _AddTableDialogState();
}

class _AddTableDialogState extends State<_AddTableDialog> {
  int _rows = 2;

  int _columns = 2;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add table')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _rows,
            decoration: const InputDecoration(
              labelText: 'Rows',
              border: OutlineInputBorder(),
            ),
            items: [
              for (int rows = 1; rows <= 10; rows++)
                DropdownMenuItem<int>(value: rows, child: Text('$rows')),
            ],
            onChanged: (rows) {
              if (rows != null) setState(() => _rows = rows);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _columns,
            decoration: const InputDecoration(
              labelText: 'Columns',
              border: OutlineInputBorder(),
            ),
            items: [
              for (int columns = 1; columns <= 10; columns++)
                DropdownMenuItem<int>(value: columns, child: Text('$columns')),
            ],
            onChanged: (columns) {
              if (columns != null) setState(() => _columns = columns);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            JournalBlock.table(
              List.generate(_rows, (_) => List.filled(_columns, '')),
            ),
          ),
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}

Future<String?> _showAddPostDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (context) => const _AddPostDialog(),
  );
}

/// The Add-post dialog, owning its own controller (see
/// [_AddImageDialog]: disposing right after `showDialog`
/// returns uses a disposed controller while the route still
/// animates out).
class _AddPostDialog extends StatefulWidget {
  const _AddPostDialog();

  @override
  State<_AddPostDialog> createState() => _AddPostDialogState();
}

class _AddPostDialogState extends State<_AddPostDialog> {
  final TextEditingController _controller = TextEditingController();

  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add post')),
      content: TextField(
        controller: _controller,
        decoration: InputDecoration(
          labelText: 'Post link *',
          border: const OutlineInputBorder(),
          errorText: _error,
        ),
        keyboardType: TextInputType.url,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () {
            final String value = _controller.text.trim();
            if (value.isEmpty) {
              setState(() => _error = 'Paste the post link.');
              return;
            }
            Navigator.of(context).pop(value);
          },
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}

/// Adds an image-grid block: several images picked from the
/// device, by image URL or by post link, into one block.
Future<JournalBlock?> _showAddGridDialog(
  BuildContext context, {
  List<JournalBlock> initial = const [],
}) {
  return showDialog<JournalBlock>(
    context: context,
    builder: (context) => _AddGridDialog(initial: initial),
  );
}

/// The Add-grid dialog, owning its own controllers (see
/// [_AddImageDialog] for why a dialog owns its controllers).
/// Files are stored in the notes folder as they are picked —
/// the same bytes fallback as the single-image dialog — so a
/// picked file keeps working after the picker is gone.
class _AddGridDialog extends StatefulWidget {
  const _AddGridDialog({this.initial = const []});

  final List<JournalBlock> initial;

  @override
  State<_AddGridDialog> createState() => _AddGridDialogState();
}

class _AddGridDialogState extends State<_AddGridDialog> {
  late List<JournalBlock> _images = List.of(widget.initial);

  final TextEditingController _urlController = TextEditingController();

  String _kind = 'url';

  String? _error;

  bool _picking = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// Picks one or more local image files and stores each in the
  /// notes folder, appending them to the grid.
  Future<void> _pickFiles() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick images for this grid',
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        allowMultiple: true,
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
      _picking = true;
      _error = null;
    });
    try {
      final StudioRepository repository = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final List<JournalBlock> stored = [];
      for (final PlatformFile file in picked) {
        final String storedName;
        if (file.bytes != null) {
          storedName = await repository.storeLocalNotesFileBytes(
            file.bytes!,
            file.name,
          );
        } else if (file.path != null) {
          storedName = await repository.storeLocalNotesFile(
            File(file.path!),
            file.name,
          );
        } else {
          continue;
        }
        stored.add(JournalBlock.image(kind: 'file', value: storedName));
      }
      if (!mounted) return;
      setState(() {
        _picking = false;
        _images = [..._images, ...stored];
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = 'Could not pick a file: $e';
      });
    }
  }

  void _addUrl() {
    final String value = _urlController.text.trim();
    if (value.isEmpty) {
      setState(
        () => _error = _kind == 'post'
            ? 'Paste the post link.'
            : 'Paste the image URL.',
      );
      return;
    }
    setState(() {
      _images = [..._images, JournalBlock.image(kind: _kind, value: value)];
      _urlController.clear();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add image grid')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_images.isNotEmpty) ...[
              // Wrap, not a GridView: a shrink-wrapped GridView
              // inside a dialog measures intrinsically and throws.
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (int index = 0; index < _images.length; index++)
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Card(
                            clipBehavior: Clip.antiAlias,
                            margin: EdgeInsets.zero,
                            child: _ImageBlockPreview(block: _images[index]),
                          ),
                          Positioned(
                            top: -8,
                            right: -8,
                            child: IconButton(
                              icon: const Icon(Icons.remove_circle, size: 20),
                              tooltip: context.tr('Remove image'),
                              onPressed: () => setState(
                                () => _images = [
                                  for (int i = 0; i < _images.length; i++)
                                    if (i != index) _images[i],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            FilledButton.icon(
              onPressed: _picking ? null : _pickFiles,
              icon: const Icon(Icons.upload_file),
              label: Text(_picking ? 'Storing…' : 'Pick files'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _picking
                  ? null
                  : () async {
                      final List<JournalBlock>? imported =
                          await showGridImportDialog(context);
                      if (imported == null || imported.isEmpty || !mounted) {
                        return;
                      }
                      setState(() {
                        _images = [..._images, ...imported];
                        _error = null;
                      });
                    },
              icon: const Icon(Icons.library_add),
              label: Text(context.tr('Import from Creator, Comics or Folders')),
            ),
            SizedBox(height: 16),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'url', label: Text(context.tr('Image URL'))),
                ButtonSegment(value: 'post', label: Text(context.tr('Post link'))),
              ],
              selected: {_kind},
              onSelectionChanged: (selection) =>
                  setState(() => _kind = selection.single),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _urlController,
                    decoration: InputDecoration(
                      labelText: _kind == 'post' ? 'Post link' : 'Image URL',
                      border: const OutlineInputBorder(),
                      errorText: _error,
                    ),
                    keyboardType: TextInputType.url,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _addUrl, child: Text(context.tr('Add'))),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: _images.isEmpty
              ? null
              : () => Navigator.of(context).pop(JournalBlock.grid(_images)),
          child: Text(context.tr('Add grid')),
        ),
      ],
    );
  }
}

/// One importable image for an image grid (§143): where it
/// came from, its label and the image block it becomes.
typedef GridImportCandidate = ({
  String group,
  String label,
  JournalBlock element,
});

JournalBlock _gridImage(NoteImage image, String caption) =>
    JournalBlock.image(kind: image.kind, value: image.value, caption: caption);

NoteImage? _manualImage(ManualPublishedWork manual) {
  if (manual.localFile != null && manual.localFile!.isNotEmpty) {
    return NoteImage.file(manual.localFile!);
  }
  final String url = manual.url.trim();
  if (url.isEmpty) {
    final String? thumb = manual.thumbnailUrl;
    if (thumb != null && thumb.isNotEmpty) return NoteImage.url(thumb);
    return manual.cover;
  }
  return parseCharacterPublicationLink(url) != null
      ? NoteImage.post(url)
      : NoteImage.url(url);
}

/// Every image an image grid can import from the app (§143):
/// Creator sections (manual works of every kind), Comics
/// (covers and pages, Creator and Fiction) and Folders (the
/// folder cover plus the cover image of each item inside,
/// resolved per section). Post-marked folder items without a
/// manual entry carry no stored URL and are skipped.
Future<List<GridImportCandidate>> gridImportCandidates(
  BuildContext context,
) async {
  final AppStorage storage = context.read<AppStorage>();
  final StudioRepository repository = StudioRepository(
    database: storage.sqlite,
  );
  final CharacterRepository characters = CharacterRepository(
    database: storage.sqlite,
  );
  final List<ManualPublishedWork> manuals = await repository
      .allManualPublished();
  final List<CreatorComic> comics = await CreatorComicsStore.all();
  final List<SectionFolder> folders = await SectionFoldersStore.all();
  final List<StudioReference> references = await repository.allReferences();
  final List<StudioCharacter> characterList = await characters.all();
  final List<StudioMaterial> materials = await repository.allMaterials();
  final List<CharacterStory> stories = await characters.allStories();
  final List<StudioNote> notes = await repository.allNotes();
  final List<LoreEntry> lore = await repository.allLoreEntries();

  final List<GridImportCandidate> candidates = [];
  for (final ManualPublishedWork manual in manuals) {
    final NoteImage? image = _manualImage(manual);
    if (image == null) continue;
    candidates.add((
      group: 'Creator · ${manual.kind.label}',
      label: manual.title,
      // A published post enters the grid as a post element
      // (§166); a local work as its image.
      element: image.kind == 'post'
          ? JournalBlock.post(image.value, caption: manual.title)
          : _gridImage(image, manual.title),
    ));
  }
  for (final StudioMaterial material in materials) {
    if (material.id == null) continue;
    candidates.add((
      group: 'Materials',
      label: '${material.name} (material)',
      element: JournalBlock.creatorItem(
        JournalBlockType.material,
        material.id!,
        caption: material.name,
      ),
    ));
  }
  for (final StudioCharacter character in characterList) {
    if (character.id == null) continue;
    candidates.add((
      group: 'Characters',
      label: '${character.name} (character)',
      element: JournalBlock.character(character.id!, caption: character.name),
    ));
  }
  for (final CreatorComic comic in comics) {
    final String scope = comic.scope == 'fiction' ? 'Fiction' : 'Creator';
    final String group = 'Comic · ${comic.title} ($scope)';
    candidates.add((
      group: group,
      label: '${comic.title} (comic)',
      element: JournalBlock.comic(comic.id, comic.scope, caption: comic.title),
    ));
    if (comic.cover != null) {
      candidates.add((
        group: group,
        label: '${comic.title} (cover)',
        element: _gridImage(comic.cover!, comic.title),
      ));
    }
    List<CreatorComicPage> chapterPages(CreatorComicChapter chapter) => [
      ...chapter.pages,
      for (final CreatorComicChapter child in chapter.children)
        ...chapterPages(child),
    ];
    final List<CreatorComicPage> pages = [
      ...comic.pages,
      for (final CreatorComicChapter chapter in comic.chapters)
        ...chapterPages(chapter),
    ];
    for (int i = 0; i < pages.length; i++) {
      final NoteImage? image = pages[i].image;
      if (image == null) continue;
      candidates.add((
        group: group,
        label: '${comic.title} · page ${i + 1}',
        element: _gridImage(image, '${comic.title} · page ${i + 1}'),
      ));
    }
  }

  NoteImage? folderItemImage(SectionFolder folder, String itemId) {
    switch (folder.section) {
      case 'comics-creator':
      case 'comics-fiction':
        return comics.where((comic) => comic.id == itemId).firstOrNull?.cover;
      case 'references':
        final StudioReference? reference = references
            .where((entry) => '${entry.id}' == itemId)
            .firstOrNull;
        if (reference == null || reference.path.trim().isEmpty) return null;
        if (reference.kind == StudioReferenceKind.file) {
          return NoteImage.file(reference.path);
        }
        return parseCharacterPublicationLink(reference.path) != null
            ? NoteImage.post(reference.path)
            : NoteImage.url(reference.path);
      case 'characters':
        final StudioCharacter? character = characterList
            .where((entry) => '${entry.id}' == itemId)
            .firstOrNull;
        final CharacterImage? image = character?.images.firstOrNull;
        if (image == null) return null;
        return image.isLocal
            ? NoteImage.file(image.path)
            : NoteImage.url(image.path);
      case 'materials':
        final StudioMaterial? material = materials
            .where((entry) => '${entry.id}' == itemId)
            .firstOrNull;
        final CharacterImage? image = material?.images.firstOrNull;
        if (image == null) return null;
        return image.isLocal
            ? NoteImage.file(image.path)
            : NoteImage.url(image.path);
      case 'stories':
        return stories
            .where((entry) => '${entry.id}' == itemId)
            .firstOrNull
            ?.cover;
      case 'notes':
        final StudioNote? note = notes
            .where((entry) => '${entry.id}' == itemId)
            .firstOrNull;
        return note?.images.firstOrNull;
      case 'lore':
        final LoreEntry? entry = lore
            .where((candidate) => '${candidate.id}' == itemId)
            .firstOrNull;
        if (entry == null) return null;
        for (final JournalBlock block in entry.blocks) {
          if (block.type == JournalBlockType.image) {
            return NoteImage(kind: block.imageKind, value: block.imageValue);
          }
        }
        return null;
      default:
        // Published Creator sections and custom categories:
        // the manual entry behind the item id.
        final ManualPublishedWork? manual = manuals
            .where((entry) => '${entry.id}' == itemId)
            .firstOrNull;
        return manual == null ? null : _manualImage(manual);
    }
  }

  JournalBlock? folderItemElement(SectionFolder folder, String itemId) {
    switch (folder.section) {
      case 'comics-creator':
      case 'comics-fiction':
        final CreatorComic? comic = comics
            .where((entry) => entry.id == itemId)
            .firstOrNull;
        return comic == null
            ? null
            : JournalBlock.comic(comic.id, comic.scope, caption: comic.title);
      case 'characters':
        final StudioCharacter? character = characterList
            .where((entry) => '${entry.id}' == itemId)
            .firstOrNull;
        return character?.id == null
            ? null
            : JournalBlock.character(character!.id!, caption: character.name);
      case 'materials':
        final StudioMaterial? material = materials
            .where((entry) => '${entry.id}' == itemId)
            .firstOrNull;
        return material?.id == null
            ? null
            : JournalBlock.creatorItem(
                JournalBlockType.material,
                material!.id!,
                caption: material.name,
              );
      default:
        return null;
    }
  }

  for (final SectionFolder folder in folders) {
    final String group = 'Folder · ${folder.section}: ${folder.title}';
    candidates.add((
      group: group,
      label: '${folder.title} (folder)',
      element: JournalBlock.folder(
        folder.id,
        folder.section,
        caption: folder.title,
      ),
    ));
    if (folder.cover != null) {
      candidates.add((
        group: group,
        label: '${folder.title} (folder cover)',
        element: _gridImage(folder.cover!, folder.title),
      ));
    }
    for (final String itemId in folder.itemIds) {
      final JournalBlock? element = folderItemElement(folder, itemId);
      if (element != null) {
        candidates.add((group: group, label: 'Item $itemId', element: element));
        continue;
      }
      final NoteImage? image = folderItemImage(folder, itemId);
      if (image == null) continue;
      candidates.add((
        group: group,
        label: 'Item $itemId',
        element: image.kind == 'post'
            ? JournalBlock.post(image.value, caption: folder.title)
            : _gridImage(image, folder.title),
      ));
    }
  }
  return candidates;
}

/// Multi-select picker over [gridImportCandidates]: tap to
/// toggle, Import adds every selected image to the grid.
Future<List<JournalBlock>?> showGridImportDialog(BuildContext context) async {
  final List<GridImportCandidate> candidates = await gridImportCandidates(
    context,
  );
  if (!context.mounted) return null;
  if (candidates.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.tr('No images to import yet in Creator, Comics or Folders.')),
      ),
    );
    return null;
  }
  final List<JournalBlock>? selected = await showDialog<List<JournalBlock>>(
    context: context,
    builder: (context) => _GridImportDialog(candidates: candidates),
  );
  if (selected == null || !context.mounted) return selected;
  // A Creator element's local file lives in its own section's
  // folder (studio_manual/, studio_references/, …), while a
  // grid image block resolves in studio_notes/ (§165): copy it
  // over on import so the grid shows and opens, and keeps
  // working if the original element is deleted.
  final StudioRepository repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final List<JournalBlock> imported = [];
  for (final JournalBlock block in selected) {
    if (block.type == JournalBlockType.image &&
        block.imageKind == 'file' &&
        await repository.localNotesFile(block.imageValue) == null) {
      final File? source = await repository.localBlockImageFile(
        block.imageValue,
      );
      if (source != null) {
        final String stored = await repository.storeLocalNotesFile(
          source,
          block.imageValue,
        );
        imported.add(
          JournalBlock.image(
            kind: 'file',
            value: stored,
            caption: block.imageCaption,
            captionSpans: block.imageCaptionSpans,
          ),
        );
        continue;
      }
    }
    imported.add(block);
  }
  return imported;
}

class _GridImportDialog extends StatefulWidget {
  const _GridImportDialog({required this.candidates});

  final List<GridImportCandidate> candidates;

  @override
  State<_GridImportDialog> createState() => _GridImportDialogState();
}

class _GridImportDialogState extends State<_GridImportDialog> {
  final Set<int> _selected = {};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final String query = _query.trim().toLowerCase();
    final List<int> visible = [
      for (int i = 0; i < widget.candidates.length; i++)
        if (query.isEmpty ||
            '${widget.candidates[i].group} ${widget.candidates[i].label}'
                .toLowerCase()
                .contains(query))
          i,
    ];
    final Map<String, List<int>> groups = {};
    for (final int index in visible) {
      groups.putIfAbsent(widget.candidates[index].group, () => []).add(index);
    }
    return AlertDialog(
      title: Text(context.tr('Import from Creator, Comics or Folders')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: context.tr('Search'),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: visible.isEmpty
                  ? Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(context.tr('Nothing matches.')),
                    )
                  // Every group — each comic and each folder
                  // included — starts rolled up (§166) and
                  // unrolls on tap; searching unrolls matches.
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final MapEntry<String, List<int>> group
                            in groups.entries)
                          ExpansionTile(
                            key: ValueKey('grid-group-${group.key}-$query'),
                            initiallyExpanded: query.isNotEmpty,
                            title: Text(group.key),
                            subtitle: Text('${group.value.length} items'),
                            children: [
                              for (final int index in group.value)
                                CheckboxListTile(
                                  value: _selected.contains(index),
                                  title: Text(widget.candidates[index].label),
                                  onChanged: (checked) => setState(() {
                                    if (checked ?? false) {
                                      _selected.add(index);
                                    } else {
                                      _selected.remove(index);
                                    }
                                  }),
                                ),
                            ],
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.of(context).pop([
                  for (final int index in _selected.toList()..sort())
                    widget.candidates[index].element,
                ]),
          child: Text('Import ${_selected.length}'),
        ),
      ],
    );
  }
}

/// Adds a link block: a URL rendered as a card, with the
/// user's own title and description for the card.
Future<JournalBlock?> _showAddLinkDialog(BuildContext context) {
  return showDialog<JournalBlock>(
    context: context,
    builder: (context) => const _AddLinkDialog(),
  );
}

/// The Add-link dialog, owning its own controllers (see
/// [_AddImageDialog] for why a dialog owns its controllers).
class _AddLinkDialog extends StatefulWidget {
  const _AddLinkDialog();

  @override
  State<_AddLinkDialog> createState() => _AddLinkDialogState();
}

class _AddLinkDialogState extends State<_AddLinkDialog> {
  final TextEditingController _urlController = TextEditingController();

  final TextEditingController _titleController = TextEditingController();

  final TextEditingController _descriptionController = TextEditingController();

  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add link')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: 'Link URL *',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Card title (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _descriptionController,
              decoration: const InputDecoration(
                labelText: 'Card description (optional)',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () {
            final String url = _urlController.text.trim();
            if (url.isEmpty) {
              setState(() => _error = 'Paste the link URL.');
              return;
            }
            final String title = _titleController.text.trim();
            final String description = _descriptionController.text.trim();
            Navigator.of(context).pop(
              JournalBlock.link(
                url: url,
                title: title.isEmpty ? null : title,
                description: description.isEmpty ? null : description,
              ),
            );
          },
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}

/// Picks any file, copies it into app storage and returns a
/// file block. Picker/storage failures are shown, never
/// silent. Never FileType.image (broken on Okami's phone).
Future<JournalBlock?> _pickFileBlock(BuildContext context) async {
  final FilePickerResult? result;
  try {
    result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pick a file to attach',
      type: FileType.any,
      withData: true,
    );
  } on Object catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not pick a file: $e')));
    }
    return null;
  }
  final PlatformFile? picked = result?.files.firstOrNull;
  if (picked == null) return null;
  try {
    final List<int>? bytes =
        picked.bytes ??
        (picked.path == null ? null : await File(picked.path!).readAsBytes());
    if (bytes == null) throw Exception('the picked file has no readable data');
    final String stored = await storeBookFile(
      Uint8List.fromList(bytes),
      picked.name,
    );
    return JournalBlock.file(title: picked.name, storedName: stored);
  } on Object catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not attach file: $e')));
    }
    return null;
  }
}
