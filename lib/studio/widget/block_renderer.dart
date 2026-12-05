import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The display blocks of a note: its stored [JournalBlock]s
/// when it has any, else one text block from its plain body.
/// Old notes (written before schema v22, body only) render
/// through this — their text is never lost.
List<JournalBlock> displayBlocksForNote(StudioNote note) {
  if (note.blocks.isNotEmpty) return note.blocks;
  if (note.body.isNotEmpty) return [JournalBlock.text(note.body)];
  return const [];
}

/// Renders an ordered block list as display widgets — the
/// read side of the shared text/block engine (see
/// [BlockEditor] for the write side).
///
/// - Text blocks render as text.
/// - Consecutive image blocks render together in a grid (never
///   a list, per the general rule); a single image block still
///   renders as a one-tile grid.
/// - Character, post, reference and context blocks render as
///   tappable tiles that open the linked content: the character
///   detail, the gallery post, the reference viewer, the lore
///   entry.
/// - Unknown block types (read back as text by
///   [JournalBlock.fromJson]) render as their text.
///
/// Set [shrinkWrap] when the list lives inside another
/// scrollable (a detail page); leave it off for a full page.
class BlockListView extends StatelessWidget {
  const BlockListView({
    super.key,
    required this.blocks,
    this.shrinkWrap = false,
    this.physics,
  });

  final List<JournalBlock> blocks;

  final bool shrinkWrap;

  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) {
    final List<Widget> sections = _sections;
    return ListView.builder(
      shrinkWrap: shrinkWrap,
      physics: physics,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: sections.length,
      itemBuilder: (context, index) => sections[index],
    );
  }

  /// The blocks grouped for display: runs of image blocks
  /// become one grid section, everything else one widget per
  /// block.
  List<Widget> get _sections {
    final List<Widget> sections = [];
    List<JournalBlock> images = [];
    void flushImages() {
      if (images.isEmpty) return;
      sections.add(_BlockImageGrid(blocks: images));
      images = [];
    }

    for (final JournalBlock block in blocks) {
      if (block.type == JournalBlockType.image) {
        images.add(block);
        continue;
      }
      flushImages();
      sections.add(_BlockDisplay(block: block));
    }
    flushImages();
    return sections;
  }
}

/// One non-image block, rendered.
class _BlockDisplay extends StatelessWidget {
  const _BlockDisplay({required this.block});

  final JournalBlock block;

  @override
  Widget build(BuildContext context) {
    return switch (block.type) {
      JournalBlockType.text => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Text(block.text, style: Theme.of(context).textTheme.bodyLarge),
      ),
      JournalBlockType.image => const SizedBox.shrink(),
      JournalBlockType.character => _CharacterBlockTile(
        characterId: block.characterId,
      ),
      JournalBlockType.post => _PostBlockTile(url: block.postUrl ?? ''),
      JournalBlockType.reference => _ReferenceBlockTile(
        referenceId: block.referenceId,
      ),
      JournalBlockType.context => _ContextBlockTile(
        loreEntryId: block.loreEntryId,
      ),
    };
  }
}

/// A run of image blocks as a grid (never a list).
class _BlockImageGrid extends StatelessWidget {
  const _BlockImageGrid({required this.blocks});

  final List<JournalBlock> blocks;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 4),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: blocks.length,
      itemBuilder: (context, index) => _BlockImageTile(block: blocks[index]),
    );
  }
}

/// One image block: a URL image, a post link tile, or a local
/// file from the notes folder (`studio_notes/`).
class _BlockImageTile extends StatelessWidget {
  const _BlockImageTile({required this.block});

  final JournalBlock block;

  @override
  Widget build(BuildContext context) {
    final String value = block.imageValue;
    switch (block.imageKind) {
      case 'post':
        return _PostImageTile(url: value, caption: block.imageCaption);
      case 'file':
        return _LocalFileImageTile(
          fileName: value,
          caption: block.imageCaption,
        );
      case 'url':
      default:
        return InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => _BlockImageViewerPage(
                imageUrl: value,
                caption: block.imageCaption,
              ),
            ),
          ),
          child: Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: CachedNetworkImage(
                    imageUrl: value,
                    cacheManager: context.read<BaseCacheManager>(),
                    fit: BoxFit.cover,
                    placeholder: (context, url) =>
                        const Center(child: HexagonalLoadingIndicator()),
                    errorWidget: (context, url, error) =>
                        const Icon(Icons.image_not_supported, size: 48),
                  ),
                ),
                if (block.imageCaption != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      block.imageCaption!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
        );
    }
  }
}

/// A local-file image block: the file from the notes folder,
/// or the placeholder when it is gone.
class _LocalFileImageTile extends StatelessWidget {
  const _LocalFileImageTile({required this.fileName, this.caption});

  final String fileName;

  final String? caption;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: StudioRepository(
        database: context.read<AppStorage>().sqlite,
      ).localNotesFile(fileName),
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        return Card(
          clipBehavior: Clip.antiAlias,
          margin: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: file == null
                    ? const Icon(Icons.image_not_supported, size: 48)
                    : Image.file(
                        file,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            const Icon(Icons.image_not_supported, size: 48),
                      ),
              ),
              if (caption != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    caption!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A post-link image block: the post opens in the gallery when
/// the link parses (same as any other post link in the app),
/// else in the browser — the image is viewable either way.
class _PostImageTile extends StatelessWidget {
  const _PostImageTile({required this.url, this.caption});

  final String url;

  final String? caption;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () => _openPostLink(context, url),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Expanded(child: Icon(Icons.photo, size: 48)),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                caption ?? url,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a post link in the gallery when it parses in-app,
/// else in the browser.
void _openPostLink(BuildContext context, String url) {
  if (url.isEmpty) return;
  if (!const E621LinkParser().open(context, url)) {
    launch(url);
  }
}

/// A character block: the character's image + name; tap opens
/// the character detail.
class _CharacterBlockTile extends StatelessWidget {
  const _CharacterBlockTile({required this.characterId});

  final int? characterId;

  @override
  Widget build(BuildContext context) {
    if (characterId == null) return const SizedBox.shrink();
    return FutureBuilder<StudioCharacter?>(
      future: CharacterRepository(
        database: context.read<AppStorage>().sqlite,
      ).get(characterId!),
      builder: (context, snapshot) {
        final StudioCharacter? character = snapshot.data;
        if (character == null) {
          return const ListTile(
            leading: Icon(Icons.person),
            title: Text('Character'),
          );
        }
        final CharacterImage? image = character.images.firstOrNull;
        return Card(
          child: ListTile(
            leading: image == null
                ? const CircleAvatar(child: Icon(Icons.person))
                : CircleAvatar(
                    backgroundImage: image.isLocal
                        ? null
                        : CachedNetworkImageProvider(
                            image.path,
                            cacheManager: context.read<BaseCacheManager>(),
                          ),
                    child: image.isLocal ? const Icon(Icons.person) : null,
                  ),
            title: Text(character.name),
            subtitle: Text(character.type.label),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) =>
                    CharacterDetailPage(characterId: character.id!),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A post block: tap opens the post in the gallery when the
/// link parses, else in the browser.
class _PostBlockTile extends StatelessWidget {
  const _PostBlockTile({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.photo),
        title: const Text('Post'),
        subtitle: Text(url, maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: () => _openPostLink(context, url),
      ),
    );
  }
}

/// A reference block: tap opens the reference viewer.
class _ReferenceBlockTile extends StatelessWidget {
  const _ReferenceBlockTile({required this.referenceId});

  final int? referenceId;

  @override
  Widget build(BuildContext context) {
    if (referenceId == null) return const SizedBox.shrink();
    return FutureBuilder<StudioReference?>(
      future: StudioRepository(
        database: context.read<AppStorage>().sqlite,
      ).getReference(referenceId!),
      builder: (context, snapshot) {
        final StudioReference? reference = snapshot.data;
        if (reference == null) {
          return const ListTile(
            leading: Icon(Icons.bookmark),
            title: Text('Reference'),
          );
        }
        return Card(
          child: ListTile(
            leading: const Icon(Icons.bookmark),
            title: Text(reference.title),
            subtitle: reference.note.isEmpty
                ? null
                : Text(
                    reference.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => ReferenceViewerPage(reference: reference),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A context block: a tappable lore chip/card opening the
/// Lore/Wiki entry.
class _ContextBlockTile extends StatelessWidget {
  const _ContextBlockTile({required this.loreEntryId});

  final int? loreEntryId;

  @override
  Widget build(BuildContext context) {
    if (loreEntryId == null) return const SizedBox.shrink();
    return FutureBuilder<LoreEntry?>(
      future: StudioRepository(
        database: context.read<AppStorage>().sqlite,
      ).getLoreEntry(loreEntryId!),
      builder: (context, snapshot) {
        final LoreEntry? entry = snapshot.data;
        if (entry == null) {
          return const ListTile(
            leading: Icon(Icons.menu_book),
            title: Text('Lore entry'),
          );
        }
        return Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: ListTile(
            leading: const Icon(Icons.menu_book),
            title: Text(entry.title),
            subtitle: Text(
              'Lore / Wiki • ${entry.source.label}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => LoreEntryDetailPage(entryId: entry.id!),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Full-screen view of one URL image from a block.
class _BlockImageViewerPage extends StatelessWidget {
  const _BlockImageViewerPage({required this.imageUrl, this.caption});

  final String imageUrl;

  final String? caption;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Image')),
      ),
      drawer: const RouterDrawer(),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(
              child: CachedNetworkImage(
                imageUrl: imageUrl,
                cacheManager: context.read<BaseCacheManager>(),
                fit: BoxFit.contain,
                placeholder: (context, url) =>
                    const HexagonalLoadingIndicator(),
                errorWidget: (context, url, error) =>
                    const Icon(Icons.image_not_supported, size: 48),
              ),
            ),
            if (caption != null)
              Padding(padding: const EdgeInsets.all(16), child: Text(caption!)),
          ],
        ),
      ),
    );
  }
}
