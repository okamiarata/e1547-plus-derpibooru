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
              child: _TileMessage(
                icon: Icons.link_off,
                title: context.tr('Could not load post'),
                subtitle: context.tr('Tap to retry'),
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
                    child: _TileMessage(
                      icon: Icons.link_off,
                      title: context.tr('Could not load post'),
                      subtitle: context.tr('Tap to retry'),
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
        onTap: onTap ?? () => openInlineLink(context, url),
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
///   a list, per the general rule); a single image block on its
///   own renders large — full-width at its own aspect, the way
///   images look when you open a pool. An image-grid block
///   renders its images in a grid. A post-link image block
///   resolves to the post's real image through the shared
///   post-link resolver — an HTML post page can never render
///   as an image.
/// - Post blocks render as feed-style Cards with the resolved
///   post's image, never as list rows and never with the raw
///   URL as text.
/// - Link blocks render as cards (favicon, title, host,
///   description) that open the link — never bare text with a
///   hyperlink.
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
      // A shrink-wrapped list lives inside another scrollable:
      // it must never capture the drag itself, or the outer
      // page sticks at this section (F-List character detail,
      // phone video 2026-12-08).
      physics:
          physics ?? (shrinkWrap ? const NeverScrollableScrollPhysics() : null),
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: sections.length,
      itemBuilder: (context, index) => sections[index],
    );
  }

  /// The blocks grouped for display: runs of image blocks
  /// become one grid section — except a lone image block,
  /// which renders large on its own (see [_BlockImageLarge]) —
  /// and everything else one widget per block.
  List<Widget> get _sections {
    final List<Widget> sections = [];
    List<JournalBlock> images = [];
    void flushImages() {
      if (images.isEmpty) return;
      if (images.length == 1) {
        sections.add(
          _BlockImageLarge(block: images.single, linkResolver: linkResolver),
        );
      } else {
        sections.add(
          _BlockImageGrid(blocks: images, linkResolver: linkResolver),
        );
      }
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
        child: LinkedJournalTextWithMediaPreviews(
          spans: block.textSpans,
          style: Theme.of(context).textTheme.bodyLarge,
          linkResolver: linkResolver,
        ),
      ),
      JournalBlockType.heading => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4, left: 4, right: 4),
        child: LinkedJournalText(
          spans: block.textSpans,
          linkResolver: linkResolver,
          style: TextStyle(
            fontSize: switch (block.headingLevel) {
              1 => 24,
              2 => 20,
              3 => 18,
              4 => 16,
              5 => 15,
              _ => 14,
            },
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      JournalBlockType.table => _withBlockCaption(
        context,
        block,
        _TableBlock(block: block, linkResolver: linkResolver),
      ),
      JournalBlockType.image => const SizedBox.shrink(),
      JournalBlockType.grid => _withBlockCaption(
        context,
        block,
        _BlockImageGrid(blocks: block.gridElements, linkResolver: linkResolver),
      ),
      JournalBlockType.character => _withBlockCaption(
        context,
        block,
        _CharacterBlockTile(characterId: block.characterId),
      ),
      JournalBlockType.post => _withBlockCaption(
        context,
        block,
        _PostBlockTile(url: block.postUrl ?? '', linkResolver: linkResolver),
      ),
      JournalBlockType.reference => _withBlockCaption(
        context,
        block,
        _ReferenceBlockTile(
          referenceId: block.referenceId,
          linkResolver: linkResolver,
        ),
      ),
      JournalBlockType.context => _withBlockCaption(
        context,
        block,
        _ContextBlockTile(loreEntryId: block.loreEntryId),
      ),
      JournalBlockType.folder => _withBlockCaption(
        context,
        block,
        _FolderBlockTile(
          folderId: block.folderId,
          section: block.folderSection,
        ),
      ),
      JournalBlockType.comic => _withBlockCaption(
        context,
        block,
        _ComicBlockTile(comicId: block.comicId, scope: block.comicScope),
      ),
      JournalBlockType.material ||
      JournalBlockType.template ||
      JournalBlockType.work ||
      JournalBlockType.manual => _withBlockCaption(
        context,
        block,
        _CreatorItemBlockTile(block: block),
      ),
      JournalBlockType.video || JournalBlockType.music => _VideoBlock(
        block: block,
        linkResolver: linkResolver,
      ),
      JournalBlockType.file => _withBlockCaption(
        context,
        block,
        Card(
          child: ListTile(
            leading: const Icon(Icons.attach_file),
            title: Text(block.fileTitle),
            subtitle: Text(context.tr('Attached file — opens externally')),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openStoredBook(context, block.fileStoredName),
          ),
        ),
      ),
      JournalBlockType.link => _withBlockCaption(
        context,
        block,
        _LinkBlockCard(block: block, linkResolver: linkResolver),
      ),
    };
  }
}

/// A table block: horizontally scrollable (a wiki table is
/// wider than the phone), the first row styled as a header
/// when [JournalBlock.tableHasHeader] is true, the rest plain
/// cells. Empty tables render nothing.
class _TableBlock extends StatelessWidget {
  const _TableBlock({required this.block, this.linkResolver});

  final JournalBlock block;

  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    final List<List<List<JournalTextSpan>>> rows = block.tableCellSpans;
    final List<List<List<JournalBlock>>> cellBlocks = block.tableCellBlocks;
    if (rows.isEmpty) return const SizedBox.shrink();
    final int columns = rows.fold(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          border: TableBorder.all(color: colors.outlineVariant),
          defaultColumnWidth: const IntrinsicColumnWidth(),
          children: [
            for (int i = 0; i < rows.length; i++)
              TableRow(
                decoration: i == 0 && block.tableHasHeader
                    ? BoxDecoration(color: colors.surfaceContainerHighest)
                    : null,
                children: [
                  for (int j = 0; j < columns; j++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (j < rows[i].length && rows[i][j].isNotEmpty)
                              LinkedJournalText(
                                spans: rows[i][j],
                                style: i == 0 && block.tableHasHeader
                                    ? const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      )
                                    : null,
                                linkResolver: linkResolver,
                              ),
                            // Element blocks inside the cell (§143),
                            // rendered like top-level blocks; an
                            // image element uses the grid tile
                            // (the display switch shrinks lone
                            // images, which the list view groups).
                            if (i < cellBlocks.length &&
                                j < cellBlocks[i].length)
                              for (final JournalBlock element
                                  in cellBlocks[i][j])
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: element.type == JournalBlockType.image
                                      ? _BlockImageTile(
                                          block: element,
                                          linkResolver: linkResolver,
                                        )
                                      : _BlockDisplay(
                                          block: element,
                                          linkResolver: linkResolver,
                                        ),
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
    );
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
      // Mixed elements (§166): each in its native presentation
      // — image/post tile, character contact, folder/comic/
      // material poster — all opening their element.
      itemBuilder: (context, index) {
        final JournalBlock element = blocks[index];
        return switch (element.type) {
          JournalBlockType.post => _PostBlockTile(
            url: element.postUrl ?? '',
            linkResolver: linkResolver,
          ),
          JournalBlockType.character => _CharacterBlockTile(
            characterId: element.characterId,
          ),
          JournalBlockType.folder => _FolderBlockTile(
            folderId: element.folderId,
            section: element.folderSection,
          ),
          JournalBlockType.comic => _ComicBlockTile(
            comicId: element.comicId,
            scope: element.comicScope,
          ),
          JournalBlockType.material => _CreatorItemBlockTile(block: element),
          _ => _BlockImageTile(block: element, linkResolver: linkResolver),
        };
      },
    );
  }
}

/// One image block on its own: large, full-width, at the
/// image's own aspect — the way images look when you open a
/// pool — not a small grid tile. A run of two or more image
/// blocks still renders as a grid (see [BlockListView]); an
/// explicit grid comes from an image-grid block.
class _BlockImageLarge extends StatelessWidget {
  const _BlockImageLarge({required this.block, this.linkResolver});

  final JournalBlock block;

  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    final String value = block.imageValue;
    final String? caption = block.imageCaption;
    switch (block.imageKind) {
      case 'post':
        return _ResolvedLargePostTile(
          url: value,
          caption: caption,
          captionSpans: block.imageCaptionSpans,
          linkResolver: linkResolver,
        );
      case 'file':
        return _LargeLocalFileImage(
          fileName: value,
          caption: caption,
          captionSpans: block.imageCaptionSpans,
          linkResolver: linkResolver,
        );
      case 'url':
      default:
        // A post link stored as a plain URL still resolves to
        // the post's image — an HTML post page can never render
        // as an image.
        if (!isDirectImageUrl(value) &&
            parseCharacterPublicationLink(value) != null) {
          return _ResolvedLargePostTile(
            url: value,
            caption: caption,
            captionSpans: block.imageCaptionSpans,
            linkResolver: linkResolver,
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _NaturalAspectImage(
                provider: CachedNetworkImageProvider(
                  value,
                  headers: mediaHttpHeaders(value, referer: block.imageReferer),
                  cacheManager: context.read<BaseCacheManager>(),
                ),
                onTap: () => openMediaViewer(
                  context,
                  imageUrl: value,
                  caption: caption,
                  referer: block.imageReferer,
                  title: context.tr('Image'),
                ),
              ),
              if (caption != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                  child: LinkedJournalText(
                    spans: block.imageCaptionSpans,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    linkResolver: linkResolver,
                  ),
                ),
            ],
          ),
        );
    }
  }
}

/// A post-link image block, large: the resolved post rendered
/// the way a pool renders it — full-width, natural aspect,
/// full resolution ([PostComicTile]) — tap opens the gallery
/// post detail. Failures render the same message card as the
/// post block, with a retry.
class _ResolvedLargePostTile extends StatefulWidget {
  const _ResolvedLargePostTile({
    required this.url,
    this.caption,
    this.captionSpans = const [],
    this.linkResolver,
  });

  final String url;

  final String? caption;

  final List<JournalTextSpan> captionSpans;

  final PublicationLinkResolver? linkResolver;

  @override
  State<_ResolvedLargePostTile> createState() => _ResolvedLargePostTileState();
}

class _ResolvedLargePostTileState extends State<_ResolvedLargePostTile> {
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
          PublicationLinkResolved(:final post) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PostComicTile(post: post),
                if (widget.caption != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                    child: LinkedJournalText(
                      spans: widget.captionSpans,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      linkResolver: widget.linkResolver,
                    ),
                  ),
              ],
            ),
          ),
          PublicationLinkFailed() => _PostBlockMessageCard(
            icon: Icons.link_off,
            title: context.tr('Post'),
            subtitle: context.tr('Could not load post — tap to retry'),
            onTap: _retry,
          ),
          PublicationLinkUnsupported() => _PostBlockMessageCard(
            icon: Icons.photo,
            title: context.tr('Post'),
            subtitle: host.isEmpty ? null : host,
            onTap: () => openInlineLink(context, widget.url),
          ),
          null =>
            snapshot.hasError
                ? _PostBlockMessageCard(
                    icon: Icons.link_off,
                    title: context.tr('Post'),
                    subtitle: context.tr('Could not load post — tap to retry'),
                    onTap: _retry,
                  )
                : Card(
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
                          Text(context.tr('Loading post…')),
                        ],
                      ),
                    ),
                  ),
        };
      },
    );
  }
}

/// A local-file image block, large: the file from the notes
/// folder at its own aspect, tap opens it full-screen — or the
/// placeholder when it is gone.
class _LargeLocalFileImage extends StatefulWidget {
  const _LargeLocalFileImage({
    required this.fileName,
    this.caption,
    this.captionSpans = const [],
    this.linkResolver,
  });

  final String fileName;

  final String? caption;

  final List<JournalTextSpan> captionSpans;

  final PublicationLinkResolver? linkResolver;

  @override
  State<_LargeLocalFileImage> createState() => _LargeLocalFileImageState();
}

class _LargeLocalFileImageState extends State<_LargeLocalFileImage> {
  late final Future<File?> _future = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).localBlockImageFile(widget.fileName);

  @override
  Widget build(BuildContext context) {
    final String? caption = widget.caption;
    final List<JournalTextSpan> captionSpans = widget.captionSpans;
    final PublicationLinkResolver? linkResolver = widget.linkResolver;
    return FutureBuilder<File?>(
      future: _future,
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        if (file == null) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Icon(Icons.image_not_supported, size: 48),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _NaturalAspectImage(
                provider: FileImage(file),
                onTap: () => openMediaViewer(
                  context,
                  file: file,
                  caption: caption,
                  title: context.tr('Image'),
                ),
              ),
              if (caption != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                  child: LinkedJournalText(
                    spans: captionSpans,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    linkResolver: linkResolver,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// An image at its own aspect ratio: the provider is resolved
/// once to read the intrinsic size, then the image renders
/// full-width in that aspect — the pool look. The aspect is
/// clamped so an extremely tall or wide image cannot stretch
/// the page (0.5–3.0). While the size is unknown a 16:9
/// placeholder shows; a failed load shows the broken-image
/// icon.
class _NaturalAspectImage extends StatefulWidget {
  const _NaturalAspectImage({required this.provider, this.onTap});

  final ImageProvider provider;

  final VoidCallback? onTap;

  @override
  State<_NaturalAspectImage> createState() => _NaturalAspectImageState();
}

class _NaturalAspectImageState extends State<_NaturalAspectImage> {
  ImageStream? _stream;

  late final ImageStreamListener _listener;

  double? _aspect;

  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _listener = ImageStreamListener(
      _onImage,
      onError: (_, _) {
        if (mounted) setState(() => _failed = true);
      },
    );
    _stream = widget.provider.resolve(ImageConfiguration.empty);
    _stream!.addListener(_listener);
  }

  @override
  void didUpdateWidget(_NaturalAspectImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _stream?.removeListener(_listener);
      setState(() {
        _aspect = null;
        _failed = false;
      });
      _stream = widget.provider.resolve(ImageConfiguration.empty);
      _stream!.addListener(_listener);
    }
  }

  void _onImage(ImageInfo info, bool _) {
    final double aspect = info.image.width / info.image.height;
    if (mounted) setState(() => _aspect = aspect.clamp(0.5, 3.0));
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const AspectRatio(
        aspectRatio: 16 / 9,
        child: Icon(Icons.image_not_supported, size: 48),
      );
    }
    final double? aspect = _aspect;
    final Widget image = aspect == null
        ? const AspectRatio(
            aspectRatio: 16 / 9,
            child: Center(child: HexagonalLoadingIndicator()),
          )
        : AspectRatio(
            aspectRatio: aspect,
            child: Image(image: widget.provider, fit: BoxFit.cover),
          );
    final VoidCallback? onTap = widget.onTap;
    if (onTap == null) return image;
    return InkWell(onTap: onTap, child: image);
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
          captionSpans: block.imageCaptionSpans,
          linkResolver: linkResolver,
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
          onTap: () => openMediaViewer(
            context,
            imageUrl: value,
            caption: block.imageCaption,
            referer: block.imageReferer,
            title: context.tr('Image'),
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
                    httpHeaders: mediaHttpHeaders(
                      value,
                      referer: block.imageReferer,
                    ),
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
                    child: LinkedJournalText(
                      spans: block.imageCaptionSpans,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      linkResolver: linkResolver,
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
class _LocalFileImageTile extends StatefulWidget {
  const _LocalFileImageTile({
    required this.fileName,
    this.caption,
    this.captionSpans = const [],
    this.linkResolver,
  });

  final String fileName;

  final String? caption;

  final List<JournalTextSpan> captionSpans;

  final PublicationLinkResolver? linkResolver;

  @override
  State<_LocalFileImageTile> createState() => _LocalFileImageTileState();
}

class _LocalFileImageTileState extends State<_LocalFileImageTile> {
  late final Future<File?> _future = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).localBlockImageFile(widget.fileName);

  @override
  Widget build(BuildContext context) {
    final String? caption = widget.caption;
    final List<JournalTextSpan> captionSpans = widget.captionSpans;
    final PublicationLinkResolver? linkResolver = widget.linkResolver;
    return FutureBuilder<File?>(
      future: _future,
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        return InkWell(
          onTap: file == null
              ? null
              : () => openMediaViewer(
                  context,
                  file: file,
                  caption: caption,
                  title: context.tr('Image'),
                ),
          child: Card(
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
                    child: LinkedJournalText(
                      spans: captionSpans,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      linkResolver: linkResolver,
                    ),
                  ),
              ],
            ),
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
                    ClipOval(
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: CharacterImageView(
                          repository: CharacterRepository(
                            database: context.read<AppStorage>().sqlite,
                          ),
                          image: image,
                        ),
                      ),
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
                bottomBar: _TileCaption(
                  title: context.tr('Post'),
                  subtitle: host,
                ),
                onTap: () => pushResolvedPostDetail(context, post),
              ),
            ),
          ),
          PublicationLinkFailed() => _PostBlockMessageCard(
            icon: Icons.link_off,
            title: context.tr('Post'),
            subtitle: context.tr('Could not load post — tap to retry'),
            onTap: _retry,
          ),
          PublicationLinkUnsupported() => _PostBlockMessageCard(
            icon: Icons.photo,
            title: context.tr('Post'),
            subtitle: host.isEmpty ? null : host,
            onTap: () => openInlineLink(context, widget.url),
          ),
          null =>
            snapshot.hasError
                ? _PostBlockMessageCard(
                    icon: Icons.link_off,
                    title: context.tr('Post'),
                    subtitle: context.tr('Could not load post — tap to retry'),
                    onTap: _retry,
                  )
                : Card(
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
                          Text(context.tr('Loading post…')),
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
  return max(post.safeAspectRatio, 0.9);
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

/// A video or music block (§143): hover cover (configured, or
/// detected from the post/page) with a play affordance; tap
/// opens the shared Gallery media viewer / audio player.
class _VideoBlock extends StatelessWidget {
  const _VideoBlock({required this.block, this.linkResolver});

  final JournalBlock block;

  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    final String url = block.videoUrl ?? '';
    final String? poster = block.videoPoster;
    final String? caption = block.videoCaption;
    final bool music = block.type == JournalBlockType.music;
    final NoteImage? cover = poster != null && poster.isNotEmpty
        ? NoteImage(kind: block.mediaPosterKind, value: poster)
        : block.mediaKind == 'post' && url.isNotEmpty
        ? NoteImage.post(url)
        : youtubeThumbnailUrl(url) != null
        ? NoteImage.url(youtubeThumbnailUrl(url)!)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: url.isEmpty ? null : () => openMediaBlock(context, block),
            child: AspectRatio(
              aspectRatio: music ? 1 : 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (cover != null)
                    CoverImage(
                      image: cover,
                      linkResolver: linkResolver,
                      interactive: false,
                    )
                  else
                    ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: Icon(
                        music ? Icons.music_note : Icons.video_library,
                        size: 56,
                      ),
                    ),
                  const Center(
                    child: CircleAvatar(
                      radius: 28,
                      child: Icon(Icons.play_arrow, size: 34),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (music && (block.musicTitle ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
              child: Text(
                block.musicTitle!,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          if (caption != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
              child: LinkedJournalText(
                spans: block.videoCaptionSpans,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                linkResolver: linkResolver,
              ),
            ),
        ],
      ),
    );
  }
}

/// A link block as a card — never bare text with a hyperlink:
/// the site's favicon, the user's title (or the host when
/// there is none), the host, and the user's description. Tap
/// opens a gallery post link in the app, anything else in the
/// browser. There is no metadata fetch: the title and
/// description are the user's own words (see [JournalBlock.link]).
class _LinkBlockCard extends StatelessWidget {
  const _LinkBlockCard({required this.block, this.linkResolver});

  final JournalBlock block;

  final PublicationLinkResolver? linkResolver;

  Future<void> _open(BuildContext context) async {
    final String url = block.linkUrl?.trim() ?? '';
    if (url.isEmpty) return;
    await openInlineLink(context, url, linkResolver: linkResolver);
  }

  @override
  Widget build(BuildContext context) {
    final String url = block.linkUrl?.trim() ?? '';
    final String host = linkHost(url);
    final String title = block.linkTitle?.trim().isNotEmpty == true
        ? block.linkTitle!.trim()
        : (host.isEmpty ? url : host);
    final String? description = block.linkDescription?.trim().isEmpty == true
        ? null
        : block.linkDescription?.trim();
    return Card(
      child: InkWell(
        onTap: url.isEmpty ? null : () => _open(context),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: SiteLinkFavicon(url: url, size: 48, fallbackSize: 40),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (host.isNotEmpty)
                      Text(
                        host,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (description != null)
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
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

/// Native poster presentation (§166): the same grid-tile
/// shape comics, folders and Creator items have in their own
/// sections — cover filling the tile, folder badge, title and
/// counts below — never a generic list row.
Widget _posterBlockCard({
  required Widget? cover,
  required IconData fallbackIcon,
  required String title,
  required String subtitle,
  required VoidCallback? onTap,
  bool folderBadge = false,
}) {
  return Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 0.9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (cover == null)
                      Center(child: Icon(fallbackIcon, size: 64))
                    else
                      cover,
                    if (folderBadge)
                      const Positioned(
                        top: 4,
                        right: 4,
                        child: MediaKindBadge(kind: MediaKind.folder),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FolderBlockTile extends StatelessWidget {
  const _FolderBlockTile({required this.folderId, required this.section});
  final String? folderId;
  final String? section;

  @override
  Widget build(BuildContext context) {
    if (folderId == null) return const SizedBox.shrink();
    return FutureBuilder<SectionFolder?>(
      future: SectionFoldersStore.byId(folderId!),
      builder: (context, snapshot) {
        final SectionFolder? folder = snapshot.data;
        if (folder != null && nsfwHiddenSwitch.value && folder.nsfw) {
          return Card(
            child: ListTile(
              leading: Icon(Icons.folder_outlined),
              title: Text(context.tr('NSFW folder hidden')),
            ),
          );
        }
        return _posterBlockCard(
          cover: folder?.cover == null
              ? null
              : CoverImage(image: folder!.cover!, interactive: false),
          fallbackIcon: Icons.folder_outlined,
          title: folder?.title ?? 'Folder',
          subtitle:
              'Folder · ${folder?.section ?? section ?? ''} · '
              '${folder?.itemIds.length ?? 0} items',
          folderBadge: true,
          onTap: folder == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SectionFoldersPage(
                      section: folder.section,
                      label: folder.title,
                      parentId: folder.id,
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// A comic block (§142): a compact card opening the Creator
/// or Fiction comic in its reader.
class _ComicBlockTile extends StatelessWidget {
  const _ComicBlockTile({required this.comicId, required this.scope});

  final String? comicId;
  final String? scope;

  @override
  Widget build(BuildContext context) {
    if (comicId == null) return const SizedBox.shrink();
    return FutureBuilder<List<CreatorComic>>(
      future: CreatorComicsStore.all(),
      builder: (context, snapshot) {
        final CreatorComic? comic = (snapshot.data ?? const <CreatorComic>[])
            .where((candidate) => candidate.id == comicId)
            .firstOrNull;
        if (comic != null && nsfwHiddenSwitch.value && comic.nsfw) {
          return Card(
            child: ListTile(
              leading: Icon(Icons.auto_stories),
              title: Text(context.tr('NSFW comic hidden')),
            ),
          );
        }
        return _posterBlockCard(
          cover: comic?.cover == null
              ? null
              : CoverImage(image: comic!.cover!, interactive: false),
          fallbackIcon: Icons.auto_stories,
          title: comic?.title ?? 'Comic',
          subtitle:
              '${context.tr('Comic')} · ${context.tr((comic?.scope ?? scope) == 'fiction' ? 'Fiction' : 'Creator')}'
              ' · ${comic?.pageCount ?? 0} ${context.tr('pages')}',
          folderBadge: true,
          onTap: comic == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CreatorComicReaderPage(comic: comic),
                  ),
                ),
        );
      },
    );
  }
}

/// Caption under a folder / comic / Creator-item block (§164),
/// like an image caption.
Widget _withBlockCaption(
  BuildContext context,
  JournalBlock block,
  Widget child,
) {
  final String? caption = block.blockCaption;
  if (caption == null || caption.isEmpty) return child;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      child,
      Padding(
        padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
        child: Text(caption, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  );
}

/// A Creator-item block (§164): material, custom template,
/// request/project or published work as a card with its cover;
/// tap opens the item (material editor, work detail, published
/// post link).
class _CreatorItemBlockTile extends StatelessWidget {
  const _CreatorItemBlockTile({required this.block});

  final JournalBlock block;

  @override
  Widget build(BuildContext context) {
    final int? id = block.creatorItemId;
    if (id == null) return const SizedBox.shrink();
    final StudioRepository repository = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    return FutureBuilder<
      ({String title, String subtitle, Widget? cover, VoidCallback? onTap})
    >(
      future: _resolve(context, repository, id),
      builder: (context, snapshot) {
        final data = snapshot.data;
        return _posterBlockCard(
          cover: data?.cover,
          fallbackIcon: switch (block.type) {
            JournalBlockType.material => Icons.inventory_2_outlined,
            JournalBlockType.template => Icons.description_outlined,
            JournalBlockType.work => Icons.assignment_outlined,
            _ => Icons.palette_outlined,
          },
          title: data?.title ?? block.type.label,
          subtitle: data?.subtitle ?? block.type.label,
          onTap: data?.onTap,
        );
      },
    );
  }

  Future<({String title, String subtitle, Widget? cover, VoidCallback? onTap})>
  _resolve(BuildContext context, StudioRepository repository, int id) async {
    switch (block.type) {
      case JournalBlockType.material:
        final StudioMaterial? material = await repository.getMaterial(id);
        if (material == null) {
          return (
            title: 'Material',
            subtitle: 'Material',
            cover: null,
            onTap: null,
          );
        }
        return (
          title: material.name,
          subtitle: material.category.isEmpty
              ? 'Material'
              : 'Material · ${material.category}',
          cover: material.mainImage == null
              ? null
              : MaterialImageView(
                  image: material.mainImage!,
                  repository: repository,
                ),
          onTap: () => showMaterialEditDialog(context, material: material),
        );
      case JournalBlockType.template:
        final StudioTemplate? template = await repository.getTemplate(id);
        if (template == null) {
          return (
            title: context.tr('Custom Template'),
            subtitle: context.tr('Custom Template'),
            cover: null,
            onTap: null,
          );
        }
        return (
          title: template.name,
          subtitle: 'Custom Template · ${template.type.label}',
          cover: template.mainImage == null
              ? null
              : TemplateImageView(
                  image: template.mainImage!,
                  repository: repository,
                ),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const CustomRequestsPage())),
        );
      case JournalBlockType.work:
        final StudioWork? work = await repository.getWork(id);
        if (work == null) {
          return (
            title: context.tr('Request / Project'),
            subtitle: context.tr('Request / Project'),
            cover: null,
            onTap: null,
          );
        }
        return (
          title: work.title,
          subtitle: '${work.kind.label} · ${work.status.label}',
          cover: null,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => WorkDetailPage(workId: work.id!)),
          ),
        );
      case JournalBlockType.manual:
        final ManualPublishedWork? manual = await repository.getManualPublished(
          id,
        );
        if (manual == null) {
          return (
            title: context.tr('Published work'),
            subtitle: context.tr('Published work'),
            cover: null,
            onTap: null,
          );
        }
        Widget? cover;
        if (manual.cover != null) {
          cover = CoverImage(image: manual.cover!, interactive: false);
        } else if (manual.thumbnailUrl != null &&
            manual.thumbnailUrl!.isNotEmpty) {
          cover = CoverImage(
            image: NoteImage.url(manual.thumbnailUrl!),
            interactive: false,
          );
        } else if (manual.url.isNotEmpty) {
          cover = CoverImage(
            image: NoteImage.post(manual.url),
            interactive: false,
          );
        } else if (manual.localFile != null) {
          final File? file = await repository.localManualFile(
            manual.localFile!,
          );
          if (file != null) cover = Image.file(file, fit: BoxFit.cover);
        }
        return (
          title: manual.title,
          subtitle: manual.kind.label,
          cover: cover,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => CreatorManualDetailPage(
                entry: manual,
                repository: repository,
              ),
            ),
          ),
        );
      default:
        return (
          title: block.type.label,
          subtitle: block.type.label,
          cover: null,
          onTap: null,
        );
    }
  }
}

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
          return const Card(
            child: ListTile(
              leading: Icon(Icons.menu_book),
              title: Text('Lore / Wiki'),
            ),
          );
        }
        // Native wiki Card (§166), the same one Feeds Wikis and
        // Gallery Wiki/Tags use — cover, wiki name, title,
        // excerpt, like/+ — never a generic list row.
        return WikiArticleCard(
          title: entry.title,
          wikiName: entry.sourceUrl == null
              ? 'Lore / Wiki · ${entry.source.label}'
              : linkHost(entry.sourceUrl!),
          url: entry.sourceUrl ?? '',
          summary: entry.plainText,
          imageUrl: entry.coverImageUrl,
          showActions: entry.sourceUrl != null,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => LoreEntryDetailPage(entryId: entry.id!),
            ),
          ),
        );
      },
    );
  }
}
