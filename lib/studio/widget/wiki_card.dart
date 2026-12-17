import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The one wiki Card used by Feeds Wikis, Gallery Wiki/Tags,
/// Saved and the Lore picker. §595: cover/hover with ONLY
/// the translucent grey box over it — title, wiki name and
/// the like + "+" actions inside the box, no extra info
/// (no excerpt/footer/solid block below). When no article
/// image is known, the first valid example post (else first
/// recent post) resolves as the cover through
/// [resolveWikiCoverUrl]; without one, a grey placeholder
/// carries the same box.
class WikiArticleCard extends StatefulWidget {
  const WikiArticleCard({
    super.key,
    required this.title,
    required this.wikiName,
    required this.url,
    this.summary = '',
    this.imageUrl,
    this.sourceKind = 'mediawiki',
    this.sourceHost,
    this.tag,
    this.examplePostIds = const [],
    this.onTap,
    this.showActions = true,
    this.contentSnapshotLoader,
    this.saved = false,
    this.footerText,
    this.coverLoader,
    this.coverInteractive = true,
    this.markKeyOverride,
    this.extraMenuItems = const [],
    this.onExtraAction,
    this.shareBody,
    this.shareImages,
    this.shareTags,
    this.shareUrl = unsetShareUrl,
    this.shareContentLoader,
  });

  /// §495: sentinel for [shareUrl] — no override (share
  /// [url]) as opposed to an explicit null (no original
  /// link, e.g. a local lore entry behind this card).
  static const Object unsetShareUrl = Object();

  /// §495: complete Share/Export content for the "+"
  /// menu, when the caller already holds it (a lore
  /// entry's blocks). Without it, a card with a
  /// [contentSnapshotLoader] resolves the full article at
  /// share time — the same fetch Download makes — instead
  /// of sharing only the card excerpt and cover.
  final String? shareBody;
  final List<String>? shareImages;
  final List<String>? shareTags;
  final Object? shareUrl;
  final Future<
    ({String? body, List<String> imageUrls, List<String> tags, String? url})?
  >
  Function()?
  shareContentLoader;

  final String title;
  final String wikiName;
  final String url;
  final String summary;
  final String? imageUrl;
  final String sourceKind;
  final String? sourceHost;
  final String? tag;
  final List<int> examplePostIds;
  final VoidCallback? onTap;
  final bool showActions;
  final Future<String?> Function()? contentSnapshotLoader;
  final bool saved;
  final String? footerText;

  /// Test seam for cover resolution.
  final Future<String?> Function()? coverLoader;

  /// False in pickers, where tapping the cover chooses.
  final bool coverInteractive;
  final String? markKeyOverride;

  /// §389: extra options inside the "+" menu; no ⋮ button.
  final List<PopupMenuEntry<String>> extraMenuItems;
  final Future<void> Function(String action)? onExtraAction;

  @override
  State<WikiArticleCard> createState() => _WikiArticleCardState();
}

class _WikiArticleCardState extends State<WikiArticleCard> {
  String? _resolvedCover;

  @override
  void initState() {
    super.initState();
    _resolveCover();
  }

  @override
  void didUpdateWidget(WikiArticleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.imageUrl != widget.imageUrl) {
      _resolvedCover = null;
      _resolveCover();
    }
  }

  Future<void> _resolveCover() async {
    if (widget.imageUrl != null) return;
    if (widget.sourceKind != 'e621' && widget.sourceKind != 'philomena') {
      return;
    }
    if (widget.examplePostIds.isEmpty &&
        (widget.tag == null || widget.tag!.isEmpty)) {
      return;
    }
    final String? cover =
        await (widget.coverLoader ??
            () => resolveWikiCoverUrl(
              sourceKind: widget.sourceKind,
              sourceHost: widget.sourceHost,
              examplePostIds: widget.examplePostIds,
              tag: widget.tag,
            ))();
    if (mounted && cover != null) {
      setState(() => _resolvedCover = cover);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? cover = widget.imageUrl ?? _resolvedCover;
    final FeedItem item = FeedItem(
      title: widget.title,
      link: widget.url,
      feedTitle: widget.wikiName,
      feedUrl: widget.url,
      imageUrl: cover,
      tags: widget.shareTags ?? const [],
    );
    // §595: actions ride inside the translucent box, white
    // on the grey, never in a block below the cover.
    final Widget? actions = widget.showActions
        ? IconTheme(
            data: const IconThemeData(color: Colors.white),
            child: FeedItemActions(
              direction: Axis.horizontal,
              key: ValueKey(widget.markKeyOverride ?? widget.url),
              item: item,
              markKeyOverride: widget.markKeyOverride,
              contentSnapshotLoader: widget.contentSnapshotLoader,
              downloadCategory: DownloadCategory.wikis,
              extraMenuItems: widget.extraMenuItems,
              onExtraAction: widget.onExtraAction,
              // §495: complete document in the "+",
              // never only excerpt + cover.
              shareBody: widget.shareBody,
              shareImageUrls: widget.shareImages,
              shareTags: widget.shareTags,
              shareUrl:
                  identical(widget.shareUrl, WikiArticleCard.unsetShareUrl)
                  ? FeedItemActions.unsetShareUrl
                  : widget.shareUrl,
              shareContentLoader:
                  widget.shareContentLoader ??
                  (widget.contentSnapshotLoader == null
                      ? null
                      : () async {
                          final String? snapshot =
                              await widget.contentSnapshotLoader!();
                          final WikiArticle? article =
                              wikiArticleFromStoredContent(
                                snapshot,
                                fallbackTitle: widget.title,
                                fallbackWikiName: widget.wikiName,
                                fallbackArticleUrl: widget.url,
                              );
                          if (article == null) return null;
                          return (
                            body: journalBlocksExportBody(article.blocks),
                            imageUrls: journalBlocksExportImages(
                              article.blocks,
                              extra: [
                                cover,
                                article.headerImageUrl,
                                article.coverImageUrl,
                              ],
                            ),
                            tags: [
                              if (article.tag != null &&
                                  article.tag!.trim().isNotEmpty)
                                article.tag!.trim(),
                            ],
                            url: shareableOriginalUrl(article.articleUrl),
                          );
                        }),
            ),
          )
        : null;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Stack(
          children: [
            if (cover != null)
              CachedNetworkImage(
                imageUrl: cover,
                httpHeaders: mediaHttpHeaders(cover, referer: widget.url),
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
                cacheManager: context.read<BaseCacheManager>(),
                placeholder: (context, url) => ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const SizedBox(
                    height: 180,
                    child: Center(child: Icon(Icons.menu_book, size: 40)),
                  ),
                ),
                errorWidget: (context, url, error) => ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const SizedBox(
                    height: 180,
                    child: Center(
                      child: Icon(Icons.image_not_supported, size: 40),
                    ),
                  ),
                ),
              )
            else
              ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const SizedBox(
                  height: 180,
                  width: double.infinity,
                  child: Center(child: Icon(Icons.menu_book, size: 40)),
                ),
              ),
            const Positioned(
              top: 4,
              right: 4,
              child: CornerBubbleIcon(icon: Icons.menu_book),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: TranslucentCoverStrip(
                title: widget.title,
                subtitle: widget.wikiName,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.saved)
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.download,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ?actions,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
