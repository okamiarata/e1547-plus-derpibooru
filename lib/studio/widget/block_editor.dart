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
    switch (type) {
      case JournalBlockType.text:
        _addBlock(JournalBlock.text(''));
      case JournalBlockType.heading:
        final JournalBlock? block = await _showAddHeadingDialog(context);
        if (block != null) _addBlock(block);
      case JournalBlockType.table:
        final JournalBlock? block = await _showAddTableDialog(context);
        if (block != null) _addBlock(block);
      case JournalBlockType.image:
        final JournalBlock? block = await _showAddImageDialog(context);
        if (block != null) _addBlock(block);
      case JournalBlockType.grid:
        final JournalBlock? block = await _showAddGridDialog(context);
        if (block != null) _addBlock(block);
      case JournalBlockType.character:
        final int? id = await _showCharacterPickerDialog(context);
        if (id != null) _addBlock(JournalBlock.character(id));
      case JournalBlockType.post:
        final String? url = await _showAddPostDialog(context);
        if (url != null) _addBlock(JournalBlock.post(url));
      case JournalBlockType.reference:
        final int? id = await _showReferencePickerDialog(context);
        if (id != null) _addBlock(JournalBlock.reference(id));
      case JournalBlockType.context:
        final int? id = await _showLorePickerDialog(context);
        if (id != null) _addBlock(JournalBlock.context(id));
      case JournalBlockType.folder:
        final SectionFolder? folder = await _showFolderPickerDialog(context);
        if (folder != null) {
          _addBlock(JournalBlock.folder(folder.id, folder.section));
        }
      case JournalBlockType.video:
        final JournalBlock? block = await _showAddVideoDialog(context);
        if (block != null) _addBlock(block);
      case JournalBlockType.link:
        final JournalBlock? block = await _showAddLinkDialog(context);
        if (block != null) _addBlock(block);
      case JournalBlockType.file:
        final JournalBlock? block = await _pickFileBlock(context);
        if (block != null) _addBlock(block);
    }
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
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'No blocks yet — add a text, image or link below.',
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<JournalBlockType>(
            enabled: widget.enabled,
            tooltip: 'Add block',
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
            child: const Chip(
              avatar: Icon(Icons.add),
              label: Text('Add block'),
            ),
          ),
        ),
      ],
    );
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
  JournalBlockType.video => Icons.videocam,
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
              tooltip: 'Delete block',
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
        return _LinkedBlockEditor(
          label: 'Character',
          icon: Icons.person,
          block: block,
          enabled: enabled,
          titleFuture: _characterName(context, block.characterId),
        );
      case JournalBlockType.post:
        return _LinkedBlockEditor(
          label: 'Post',
          icon: Icons.photo,
          block: block,
          enabled: enabled,
          titleFuture: Future.value(block.postUrl ?? ''),
        );
      case JournalBlockType.reference:
        return _LinkedBlockEditor(
          label: 'Reference',
          icon: Icons.bookmark,
          block: block,
          enabled: enabled,
          titleFuture: _referenceTitle(context, block.referenceId),
        );
      case JournalBlockType.folder:
        return _LinkedBlockEditor(
          label: 'Folder',
          icon: Icons.folder_outlined,
          block: block,
          enabled: enabled,
          titleFuture: _folderTitle(block.folderId),
        );
      case JournalBlockType.context:
        return _LinkedBlockEditor(
          label: 'Context — Lore / Wiki',
          icon: Icons.menu_book,
          block: block,
          enabled: enabled,
          titleFuture: _loreTitle(context, block.loreEntryId),
        );
      case JournalBlockType.video:
        return _VideoBlockEditor(
          block: block,
          enabled: enabled,
          onChanged: onBlockChanged,
        );
      case JournalBlockType.file:
        return ListTile(
          leading: const Icon(Icons.attach_file),
          title: Text(block.fileTitle),
          subtitle: const Text('Attached file'),
          contentPadding: EdgeInsets.zero,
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
class _GridBlockEditor extends StatelessWidget {
  const _GridBlockEditor({
    required this.block,
    required this.enabled,
    required this.onChanged,
  });

  final JournalBlock block;

  final bool enabled;

  final ValueChanged<JournalBlock> onChanged;

  @override
  Widget build(BuildContext context) {
    final List<JournalBlock> images = block.gridImages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.grid_view),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Image grid — ${images.length} image${images.length == 1 ? '' : 's'}',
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
                      if (updated != null) onChanged(updated);
                    }
                  : null,
              icon: const Icon(Icons.edit),
              label: const Text('Edit'),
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
                    child: _ImageBlockPreview(block: image),
                  ),
                ),
            ],
          ),
        ],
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

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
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
              child: Text(
                'Link',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _urlController,
          decoration: const InputDecoration(
            labelText: 'Link URL *',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
          enabled: widget.enabled,
          onChanged: (_) => _emit(),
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
/// journal or story can carry a real table too.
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

  void _emit(List<List<String>> rows, {bool? hasHeader}) {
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
    onChanged(
      JournalBlock.table(
        rows,
        hasHeader: hasHeader ?? block.tableHasHeader,
        cellSpans: cellSpans,
      ),
    );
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
              child: Text(
                'Table',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Header row'),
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
                        width: 120,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: TextFormField(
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
                            onChanged: (value) => _setCell(row, column, value),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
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
              label: const Text('Add row'),
            ),
            TextButton.icon(
              onPressed: enabled
                  ? () => _emit([
                      for (final List<String> row in rows) [...row, ''],
                    ])
                  : null,
              icon: const Icon(Icons.add),
              label: const Text('Add column'),
            ),
          ],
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
          ).localNotesFile(value),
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
                title: 'Image',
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
              title: 'Image',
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

/// Editor for a video block: URL, optional poster and caption.
/// Tap the preview to open the shared media viewer.
class _VideoBlockEditor extends StatefulWidget {
  const _VideoBlockEditor({
    required this.block,
    required this.enabled,
    required this.onChanged,
  });

  final JournalBlock block;
  final bool enabled;
  final ValueChanged<JournalBlock> onChanged;

  @override
  State<_VideoBlockEditor> createState() => _VideoBlockEditorState();
}

class _VideoBlockEditorState extends State<_VideoBlockEditor> {
  late final TextEditingController _urlController = TextEditingController(
    text: widget.block.videoUrl ?? '',
  );
  late final TextEditingController _posterController = TextEditingController(
    text: widget.block.videoPoster ?? '',
  );
  late final TextEditingController _captionController = TextEditingController(
    text: widget.block.videoCaption ?? '',
  );

  @override
  void dispose() {
    _urlController.dispose();
    _posterController.dispose();
    _captionController.dispose();
    super.dispose();
  }

  void _emit() {
    widget.onChanged(
      JournalBlock.video(
        url: _urlController.text.trim(),
        poster: _posterController.text.trim().isEmpty
            ? null
            : _posterController.text.trim(),
        caption: _captionController.text.trim().isEmpty
            ? null
            : _captionController.text.trim(),
        referer: widget.block.videoReferer,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String url = widget.block.videoUrl ?? '';
    final String? poster = widget.block.videoPoster;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.videocam),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Video',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 16 / 9,
          child: InkWell(
            onTap: url.isEmpty
                ? null
                : () => openMediaViewer(
                    context,
                    videoUrl: url,
                    posterUrl: poster,
                    caption: widget.block.videoCaption,
                    referer: widget.block.videoReferer,
                    title: 'Video',
                  ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (poster != null && poster.isNotEmpty)
                  CachedNetworkImage(
                    imageUrl: poster,
                    httpHeaders: mediaHttpHeaders(
                      poster,
                      referer: widget.block.videoReferer,
                    ),
                    cacheManager: context.read<BaseCacheManager>(),
                    fit: BoxFit.cover,
                    errorWidget: (context, url, error) => ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: const Icon(Icons.video_library, size: 48),
                    ),
                  )
                else
                  ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Icon(Icons.video_library, size: 48),
                  ),
                const Center(
                  child: CircleAvatar(child: Icon(Icons.play_arrow)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _urlController,
          decoration: const InputDecoration(
            labelText: 'Video URL *',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
          enabled: widget.enabled,
          onChanged: (_) => _emit(),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _posterController,
          decoration: const InputDecoration(
            labelText: 'Poster image URL (optional)',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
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

Future<JournalBlock?> _showAddVideoDialog(BuildContext context) {
  return showDialog<JournalBlock>(
    context: context,
    builder: (context) => const _AddVideoDialog(),
  );
}

class _AddVideoDialog extends StatefulWidget {
  const _AddVideoDialog();

  @override
  State<_AddVideoDialog> createState() => _AddVideoDialogState();
}

class _AddVideoDialogState extends State<_AddVideoDialog> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _posterController = TextEditingController();
  final TextEditingController _captionController = TextEditingController();

  @override
  void dispose() {
    _urlController.dispose();
    _posterController.dispose();
    _captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add video'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: 'Video URL *',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _posterController,
              decoration: const InputDecoration(
                labelText: 'Poster image URL (optional)',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _captionController,
              decoration: const InputDecoration(
                labelText: 'Caption (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final String url = _urlController.text.trim();
            if (url.isEmpty) return;
            Navigator.of(context).pop(
              JournalBlock.video(
                url: url,
                poster: _posterController.text.trim().isEmpty
                    ? null
                    : _posterController.text.trim(),
                caption: _captionController.text.trim().isEmpty
                    ? null
                    : _captionController.text.trim(),
              ),
            );
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}

/// The editor view of a linked block (character, post,
/// reference, context): the linked item's title, resolved
/// lazily.
class _LinkedBlockEditor extends StatelessWidget {
  const _LinkedBlockEditor({
    required this.label,
    required this.icon,
    required this.block,
    required this.enabled,
    required this.titleFuture,
  });

  final String label;

  final IconData icon;

  final JournalBlock block;

  final bool enabled;

  final Future<String> titleFuture;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: titleFuture,
      builder: (context, snapshot) {
        return Row(
          children: [
            Icon(icon),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Theme.of(context).textTheme.titleSmall),
                  Text(
                    snapshot.data ?? '…',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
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
      title: 'Pick a character',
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
      title: 'Pick a reference',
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
      const SnackBar(
        content: Text(
          'No folders yet. Create one in References, Materials, '
          'Characters, Stories or Lore / Wiki.',
        ),
      ),
    );
    return null;
  }
  return showDialog<SectionFolder>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Link folder'),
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

Future<int?> _showLorePickerDialog(BuildContext context) async {
  final List<LoreEntry> entries = await StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).allLoreEntries();
  if (!context.mounted) return null;
  return showDialog<int>(
    context: context,
    builder: (context) => _PickerDialog<LoreEntry>(
      title: 'Pick a lore entry',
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
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: filtered.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Nothing here yet.'),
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
          child: const Text('Cancel'),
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
      title: const Text('Add image'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'url', label: Text('Image URL')),
              ButtonSegment(value: 'post', label: Text('Post link')),
              ButtonSegment(value: 'file', label: Text('File')),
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
          child: const Text('Cancel'),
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
            child: const Text('Add'),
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
      title: const Text('Add heading'),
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
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            JournalBlock.heading(_textController.text.trim(), level: _level),
          ),
          child: const Text('Add'),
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
      title: const Text('Add table'),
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
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            JournalBlock.table(
              List.generate(_rows, (_) => List.filled(_columns, '')),
            ),
          ),
          child: const Text('Add'),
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
      title: const Text('Add post'),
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
          child: const Text('Cancel'),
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
          child: const Text('Add'),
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
      title: const Text('Add image grid'),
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
                              tooltip: 'Remove image',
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
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'url', label: Text('Image URL')),
                ButtonSegment(value: 'post', label: Text('Post link')),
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
                FilledButton(onPressed: _addUrl, child: const Text('Add')),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _images.isEmpty
              ? null
              : () => Navigator.of(context).pop(JournalBlock.grid(_images)),
          child: const Text('Add grid'),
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
      title: const Text('Add link'),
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
          child: const Text('Cancel'),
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
          child: const Text('Add'),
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
