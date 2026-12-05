import 'dart:io';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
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

/// Resolves a post link for display through the shared
/// [resolvePublicationLink] — the same helper the References
/// grid, the manual viewer and the template editor use — with
/// the stored FurAffinity session cookies when the link is on
/// FurAffinity (mirrors the manual viewer's `_resolve`).
/// [linkResolver] caches the resolution per link, so a tile
/// that rebuilds or scrolls back never re-fetches.
Future<PublicationLinkResolution> resolvePostLinkForTile(
  BuildContext context,
  String url,
  PublicationLinkResolver linkResolver,
) async {
  final String? cookie;
  try {
    cookie = isFurAffinityHost(Uri.parse(url).host)
        ? await furAffinitySessionCookie(context)
        : null;
  } on Object {
    return linkResolver.resolve(url);
  }
  return linkResolver.resolve(url, furAffinityCookie: cookie);
}

/// The host of a URL for display (never the raw URL): '' when
/// the value is not a URL at all.
String linkHost(String url) => Uri.tryParse(url.trim())?.host ?? '';

/// A post link as a grid tile: while the post loads, a loading
/// tile; once resolved, the post's real gallery tile (tap opens
/// the gallery post detail); on failure a retry tile; a link no
/// source supports renders as an icon + host tile that opens in
/// the browser. The raw URL is never the tile's text — see
/// [ExternalLinkGridTile].
class ResolvedPostGridTile extends StatefulWidget {
  const ResolvedPostGridTile({
    super.key,
    required this.url,
    this.caption,
    this.linkResolver,
  });

  final String url;

  final String? caption;

  final PublicationLinkResolver? linkResolver;

  @override
  State<ResolvedPostGridTile> createState() => _ResolvedPostGridTileState();
}

class _ResolvedPostGridTileState extends State<ResolvedPostGridTile> {
  late final PublicationLinkResolver _ownResolver = PublicationLinkResolver();

  PublicationLinkResolver get _resolver => widget.linkResolver ?? _ownResolver;

  late Future<PublicationLinkResolution> _resolution;

  @override
  void initState() {
    super.initState();
    _resolution = resolvePostLinkForTile(context, widget.url, _resolver);
  }

  void _retry() {
    _resolver.invalidate(widget.url);
    setState(() {
      _resolution = resolvePostLinkForTile(context, widget.url, _resolver);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PublicationLinkResolution>(
      future: _resolution,
      builder: (context, snapshot) {
        final PublicationLinkResolution? resolution = snapshot.data;
        return switch (resolution) {
          PublicationLinkResolved(:final post) => Theme(
            data: Theme.of(context).copyWith(
              cardTheme: Theme.of(
                context,
              ).cardTheme.copyWith(margin: EdgeInsets.zero),
            ),
            child: PostImageTile(
              post: post,
              bottomBar: widget.caption == null
                  ? null
                  : _TileCaption(title: widget.caption!),
              onTap: () => pushResolvedPostDetail(context, post),
            ),
          ),
          PublicationLinkFailed() => Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: InkWell(
              onTap: _retry,
              child: const _TileMessage(
                icon: Icons.link_off,
                title: 'Could not load post',
                subtitle: 'Tap to retry',
              ),
            ),
          ),
          PublicationLinkUnsupported() => ExternalLinkGridTile(
            url: widget.url,
            icon: Icons.photo,
          ),
          null => Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: snapshot.hasError
                ? InkWell(
                    onTap: _retry,
                    child: const _TileMessage(
                      icon: Icons.link_off,
                      title: 'Could not load post',
                      subtitle: 'Tap to retry',
                    ),
                  )
                : const Center(child: HexagonalLoadingIndicator()),
          ),
        };
      },
    );
  }
}

/// A link no source can resolve as a grid tile: an icon and
/// the link's host — never the raw URL — tap opens it in the
/// browser (or [onTap] when given). The same fallback the
/// References grid uses for external links.
class ExternalLinkGridTile extends StatelessWidget {
  const ExternalLinkGridTile({
    super.key,
    required this.url,
    this.icon = Icons.link,
    this.onTap,
  });

  final String url;

  final IconData icon;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String host = linkHost(url);
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap ?? () => launch(url),
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: dimTextColor(context)),
                if (host.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The caption strip under a grid tile's media: a title and an
/// optional subtitle — the same strip the References grid puts
/// under its tiles.
class _TileCaption extends StatelessWidget {
  const _TileCaption({required this.title, this.subtitle});

  final String title;

  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).cardColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

/// A centered icon + title + subtitle message filling a grid
/// tile (loading failures, placeholders).
class _TileMessage extends StatelessWidget {
  const _TileMessage({required this.icon, required this.title, this.subtitle});

  final IconData icon;

  final String title;

  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 40, color: dimTextColor(context)),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A grid tile with media filling it and a caption strip
/// below — the journal's tile frame for file/URL media.
class _BlockMediaTile extends StatelessWidget {
  const _BlockMediaTile({
    required this.media,
    required this.title,
    this.subtitle,
    this.onTap,
  });

  final Widget media;

  final String title;

  final String? subtitle;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: media),
            _TileCaption(title: title, subtitle: subtitle),
          ],
        ),
      ),
    );
  }
}

/// Renders an ordered block list as display widgets — the
/// read side of the shared text/block engine (see
/// [BlockEditor] for the write side).
///
/// - Text blocks render as text.
/// - Consecutive image blocks render together in a grid (never
///   a list, per the general rule); a single image block still
///   renders as a one-tile grid. A post-link image block
///   resolves to the post's real image through the shared
///   post-link resolver — an HTML post page can never render
///   as an image.
/// - Post blocks render as feed-style Cards with the resolved
///   post's image, never as list rows and never with the raw
///   URL as text.
/// - Reference blocks render as grid tiles, like the
///   References grid; character and context blocks render as
///   compact cards that open the linked content.
/// - A link no source can resolve renders as an icon + host
///   tile (or card) that opens in the browser — the raw URL is
///   never the tile's text.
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
    this.linkResolver,
  });

  final List<JournalBlock> blocks;

  final bool shrinkWrap;

  final ScrollPhysics? physics;

  /// The shared post-link resolver for the post, image-post
  /// and reference tiles: one resolver per page, so the same
  /// link resolves once. When null each tile resolves with
  /// its own.
  final PublicationLinkResolver? linkResolver;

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
      sections.add(_BlockImageGrid(blocks: images, linkResolver: linkResolver));
      images = [];
    }

    for (final JournalBlock block in blocks) {
      if (block.type == JournalBlockType.image) {
        images.add(block);
        continue;
      }
      flushImages();
      sections.add(_BlockDisplay(block: block, linkResolver: linkResolver));
    }
    flushImages();
    return sections;
  }
}

/// One non-image block, rendered.
class _BlockDisplay extends StatelessWidget {
  const _BlockDisplay({required this.block, this.linkResolver});

  final JournalBlock block;

  final PublicationLinkResolver? linkResolver;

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
      JournalBlockType.post => _PostBlockTile(
        url: block.postUrl ?? '',
        linkResolver: linkResolver,
      ),
      JournalBlockType.reference => _ReferenceBlockTile(
        referenceId: block.referenceId,
        linkResolver: linkResolver,
      ),
      JournalBlockType.context => _ContextBlockTile(
        loreEntryId: block.loreEntryId,
      ),
    };
  }
}

/// A run of image blocks as a grid (never a list).
class _BlockImageGrid extends StatelessWidget {
  const _BlockImageGrid({required this.blocks, this.linkResolver});

  final List<JournalBlock> blocks;

  final PublicationLinkResolver? linkResolver;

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
      itemBuilder: (context, index) =>
          _BlockImageTile(block: blocks[index], linkResolver: linkResolver),
    );
  }
}

/// One image block: a URL image, a post link tile, or a local
/// file from the notes folder (`studio_notes/`).
class _BlockImageTile extends StatelessWidget {
  const _BlockImageTile({required this.block, this.linkResolver});

  final JournalBlock block;

  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    final String value = block.imageValue;
    switch (block.imageKind) {
      case 'post':
        return ResolvedPostGridTile(
          url: value,
          caption: block.imageCaption,
          linkResolver: linkResolver,
        );
      case 'file':
        return _LocalFileImageTile(
          fileName: value,
          caption: block.imageCaption,
        );
      case 'url':
      default:
        // A post link stored as a plain URL still resolves to
        // the post's image — an HTML post page can never render
        // as an image.
        if (!isDirectImageUrl(value) &&
            parseCharacterPublicationLink(value) != null) {
          return ResolvedPostGridTile(
            url: value,
            caption: block.imageCaption,
            linkResolver: linkResolver,
          );
        }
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

/// A character block: the character's image + name as a
/// compact card; tap opens the character detail.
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
        final CharacterImage? image = character?.images.firstOrNull;
        return Card(
          child: InkWell(
            onTap: character == null
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          CharacterDetailPage(characterId: character.id!),
                    ),
                  ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  if (image == null)
                    const CircleAvatar(child: Icon(Icons.person))
                  else
                    CircleAvatar(
                      backgroundImage: image.isLocal
                          ? null
                          : CachedNetworkImageProvider(
                              image.path,
                              cacheManager: context.read<BaseCacheManager>(),
                            ),
                      child: image.isLocal ? const Icon(Icons.person) : null,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          character?.name ?? 'Character',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (character != null)
                          Text(
                            character.type.label,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A post block as a feed-style Card: the resolved post's
/// image as the header with a "Post • <host>" strip below, tap
/// opens the gallery post detail. While it loads, a loading
/// card; a post that fails to load offers a retry; a link no
/// source supports is a compact card with the host, tap opens
/// it in the browser. The raw URL is never shown.
class _PostBlockTile extends StatefulWidget {
  const _PostBlockTile({required this.url, this.linkResolver});

  final String url;

  final PublicationLinkResolver? linkResolver;

  @override
  State<_PostBlockTile> createState() => _PostBlockTileState();
}

class _PostBlockTileState extends State<_PostBlockTile> {
  late final PublicationLinkResolver _ownResolver = PublicationLinkResolver();

  PublicationLinkResolver get _resolver => widget.linkResolver ?? _ownResolver;

  late Future<PublicationLinkResolution> _resolution;

  @override
  void initState() {
    super.initState();
    _resolution = resolvePostLinkForTile(context, widget.url, _resolver);
  }

  void _retry() {
    _resolver.invalidate(widget.url);
    setState(() {
      _resolution = resolvePostLinkForTile(context, widget.url, _resolver);
    });
  }

  @override
  Widget build(BuildContext context) {
    final String host = linkHost(widget.url);
    return FutureBuilder<PublicationLinkResolution>(
      future: _resolution,
      builder: (context, snapshot) {
        final PublicationLinkResolution? resolution = snapshot.data;
        return switch (resolution) {
          PublicationLinkResolved(:final post) => ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 400),
            child: AspectRatio(
              aspectRatio: _postAspect(post),
              child: PostImageTile(
                post: post,
                bottomBar: _TileCaption(title: 'Post', subtitle: host),
                onTap: () => pushResolvedPostDetail(context, post),
              ),
            ),
          ),
          PublicationLinkFailed() => _PostBlockMessageCard(
            icon: Icons.link_off,
            title: 'Post',
            subtitle: 'Could not load post — tap to retry',
            onTap: _retry,
          ),
          PublicationLinkUnsupported() => _PostBlockMessageCard(
            icon: Icons.photo,
            title: 'Post',
            subtitle: host.isEmpty ? null : host,
            onTap: () => launch(widget.url),
          ),
          null =>
            snapshot.hasError
                ? _PostBlockMessageCard(
                    icon: Icons.link_off,
                    title: 'Post',
                    subtitle: 'Could not load post — tap to retry',
                    onTap: _retry,
                  )
                : const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 12),
                          Text('Loading post…'),
                        ],
                      ),
                    ),
                  ),
        };
      },
    );
  }
}

/// The aspect ratio of a resolved post's image, floored so a
/// very tall image does not stretch the card (same floor as
/// the feed's post card).
double _postAspect(Post post) {
  if (post.height <= 0) return 1;
  return max(post.width / post.height, 0.9);
}

/// A compact post card: icon + title + subtitle, no raw URL.
class _PostBlockMessageCard extends StatelessWidget {
  const _PostBlockMessageCard({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
  });

  final IconData icon;

  final String title;

  final String? subtitle;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tile in the journal's 2-column grid (a single block
/// still renders as a one-tile grid, never a list).
Widget _oneTileGrid(Widget tile) => GridView.builder(
  shrinkWrap: true,
  physics: const NeverScrollableScrollPhysics(),
  padding: const EdgeInsets.symmetric(vertical: 4),
  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 2,
    mainAxisSpacing: 4,
    crossAxisSpacing: 4,
  ),
  itemCount: 1,
  itemBuilder: (context, index) => tile,
);

/// A reference block as a grid tile — never a list row:
/// references are images/posts, so they render like the
/// References grid (a one-tile grid when alone). Tap opens the
/// reference viewer, or the gallery post detail when the
/// reference resolves to a post.
class _ReferenceBlockTile extends StatelessWidget {
  const _ReferenceBlockTile({required this.referenceId, this.linkResolver});

  final int? referenceId;

  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    if (referenceId == null) return const SizedBox.shrink();
    return FutureBuilder<StudioReference?>(
      future: StudioRepository(
        database: context.read<AppStorage>().sqlite,
      ).getReference(referenceId!),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _oneTileGrid(
            const Card(
              margin: EdgeInsets.zero,
              child: Center(child: HexagonalLoadingIndicator()),
            ),
          );
        }
        final StudioReference? reference = snapshot.data;
        if (reference == null) return const SizedBox.shrink();
        return _oneTileGrid(
          _ReferenceBlockGridTile(
            reference: reference,
            linkResolver: linkResolver,
          ),
        );
      },
    );
  }
}

/// One reference as a grid tile, mirroring the References
/// grid: local files and direct URLs show their image, post
/// links resolve to the post's gallery tile, anything else is
/// an icon + host tile — the raw path is never shown.
class _ReferenceBlockGridTile extends StatelessWidget {
  const _ReferenceBlockGridTile({required this.reference, this.linkResolver});

  final StudioReference reference;

  final PublicationLinkResolver? linkResolver;

  void _openViewer(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ReferenceViewerPage(reference: reference),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return switch (reference.kind) {
      StudioReferenceKind.file => _ReferenceFileTile(reference: reference),
      StudioReferenceKind.url => _BlockMediaTile(
        media: CachedNetworkImage(
          imageUrl: reference.path,
          cacheManager: context.read<BaseCacheManager>(),
          fit: BoxFit.cover,
          placeholder: (context, url) =>
              const Center(child: HexagonalLoadingIndicator()),
          errorWidget: (context, url, error) =>
              const Icon(Icons.image_not_supported, size: 48),
        ),
        title: reference.title,
        subtitle: reference.note.isEmpty ? null : reference.note,
        onTap: () => _openViewer(context),
      ),
      StudioReferenceKind.link =>
        parseCharacterPublicationLink(reference.path) == null
            ? ExternalLinkGridTile(
                url: reference.path,
                onTap: () => _openViewer(context),
              )
            : ResolvedPostGridTile(
                url: reference.path,
                caption: reference.title,
                linkResolver: linkResolver,
              ),
      StudioReferenceKind.video =>
        parseCharacterPublicationLink(reference.path) != null
            ? ResolvedPostGridTile(
                url: reference.path,
                caption: reference.title,
                linkResolver: linkResolver,
              )
            : ExternalLinkGridTile(
                url: reference.path,
                icon: Icons.video_library,
                onTap: () => _openViewer(context),
              ),
    };
  }
}

/// A local-file reference as a grid tile: the stored image,
/// or the placeholder when it is gone.
class _ReferenceFileTile extends StatelessWidget {
  const _ReferenceFileTile({required this.reference});

  final StudioReference reference;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: StudioRepository(
        database: context.read<AppStorage>().sqlite,
      ).localReferenceFile(reference.path),
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        return _BlockMediaTile(
          media: file == null
              ? const Icon(Icons.image_not_supported, size: 48)
              : Image.file(
                  file,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) =>
                      const Icon(Icons.image_not_supported, size: 48),
                ),
          title: reference.title,
          subtitle: reference.note.isEmpty ? null : reference.note,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => ReferenceViewerPage(reference: reference),
            ),
          ),
        );
      },
    );
  }
}

/// A context block: a compact card opening the Lore/Wiki
/// entry.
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
        return Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: InkWell(
            onTap: entry == null
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          LoreEntryDetailPage(entryId: entry.id!),
                    ),
                  ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.menu_book),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          entry?.title ?? 'Lore entry',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (entry != null)
                          Text(
                            'Lore / Wiki • ${entry.source.label}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ],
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
