import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/flag/flag.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/widget/wallpapers.dart';
import 'package:e1547/ticket/ticket.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

List<PopupMenuItem<VoidCallback>> postMenuPostActions(
  BuildContext context,
  Post post,
) {
  final CreatorDetailData? creator = CreatorDetailScope.of(context);
  final String? rawShareUrl =
      creator?.shareUrl ??
      (creator == null
          ? postPageUrl(post: post, host: context.read<Client>().identity.host)
          : null);
  final String? shareUrl = (rawShareUrl == null || rawShareUrl.isEmpty)
      ? null
      : rawShareUrl;
  return [
    if (creator != null) ...[
      PopupMenuTile(
        value: creator.onEdit,
        title: context.tr('Edit'),
        icon: Icons.edit,
      ),
      if (creator.onDelete != null)
        PopupMenuTile(
          value: creator.onDelete!,
          title: context.tr('Delete'),
          icon: Icons.delete,
        ),
    ],
    // §491: Share/Export open the format chooser (link,
    // Markdown, PDF, EPUB with the complete post) instead
    // of dropping straight to a .txt with only the link.
    // Shown even without a share URL (local Creator work).
    PopupMenuTile(
      value: () async {
        // §531: added Creator notes travel complete in
        // every format, loaded fresh at export time.
        final String? notesSection = await creator?.exportNotesSection?.call();
        if (!context.mounted) return;
        await shareOrExportPost(
          context,
          post,
          export: false,
          shareUrl: shareUrl,
          artistName: creator?.artistName,
          host: creator == null ? context.read<Client>().identity.host : null,
          fallbackTitle: creator == null ? null : 'Creator work',
          notesSection: notesSection,
        );
      },
      title: context.tr('Share'),
      icon: Icons.share,
    ),
    PopupMenuTile(
      value: () async {
        // §531: added Creator notes travel complete in
        // every format, loaded fresh at export time.
        final String? notesSection = await creator?.exportNotesSection?.call();
        if (!context.mounted) return;
        await shareOrExportPost(
          context,
          post,
          export: true,
          shareUrl: shareUrl,
          artistName: creator?.artistName,
          host: creator == null ? context.read<Client>().identity.host : null,
          fallbackTitle: creator == null ? null : 'Creator work',
          notesSection: notesSection,
        );
      },
      title: context.tr('Export'),
      icon: Icons.file_download_outlined,
    ),
    // §714: MangaDex Library status, guest local /
    // signed-in account sync.
    if (creator == null && postHasMangaLibraryStatus(context, post))
      PopupMenuTile(
        value: () => showMangaLibraryStatusPicker(context, post),
        title: context.tr('Reading status'),
        icon: Icons.menu_book,
      ),
    if (creator == null && post.file != null)
      PopupMenuTile(
        value: () => postDownloadingNotification(context, {post}),
        title: context.tr('Download'),
        icon: Icons.file_download,
      ),
    // §399/§653: still images set directly; image/GIF/video
    // posts can join Wallpapers folders/rotation/live.
    if (post.type == PostType.image &&
        wallpaperImageUrl(post.file ?? post.sample))
      PopupMenuTile(
        value: () => showWallpaperResult(
          context,
          setBackgroundFromUrl(
            (post.file ?? post.sample)!,
            title: 'post-${post.id}',
          ),
        ),
        title: context.tr('Set as background'),
        icon: Icons.wallpaper_outlined,
      ),
    if (post.file != null &&
        (post.type == PostType.image || post.type == PostType.video))
      PopupMenuTile(
        value: () => addPostToWallpapers(
          context,
          post,
          host: context.read<Client>().identity.host,
          postUrl: shareUrl ?? '',
        ),
        title: context.tr('Add to Wallpapers'),
        icon: Icons.collections_outlined,
      ),
    if (shareUrl != null)
      PopupMenuTile(
        value: () async => launch(shareUrl),
        title: context.tr('Browse'),
        icon: Icons.open_in_browser,
      ),
    if (shareUrl != null)
      PopupMenuTile(
        value: () async {
          final String url = shareUrl;
          await Clipboard.setData(ClipboardData(text: url));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 2),
                content: Text('Copied URL: $url'),
              ),
            );
          }
        },
        title: context.tr('Copy URL'),
        icon: Icons.link,
      ),
  ];
}

List<PopupMenuItem<VoidCallback>> postMenuUserActions(
  BuildContext context,
  Post post,
) {
  // §409 Creator has its own Edit and Notes; no server
  // edit/comment/report actions on a Creator element.
  if (CreatorDetailScope.of(context) != null) return [];
  final cacheSize = context.read<ImageCacheSize?>()?.size;
  final String host = context.read<Client>().identity.host;
  // Bluesky, Twitter, DeviantArt and Yerf have no post editing,
  // comments section, reports or flags in the app.
  if (isBlueskyHost(host) ||
      isPixivHost(host) ||
      isRedditHost(host) ||
      isAnthroArtHost(host) ||
      isInkbunnyHost(host) ||
      isRule34Host(host) ||
      isFursuitDbHost(host) ||
      isReadOnlyCustomHostGalleryHost(host) ||
      isWildDreamHost(host) ||
      isBoothHost(host) ||
      isItchHost(host) ||
      isSoFurryHost(host) ||
      isTwitterHost(host) ||
      isDeviantArtHost(host) ||
      isYerfHost(host)) {
    return [];
  }
  return [
    PopupMenuTile(
      title: context.tr('Edit'),
      icon: Icons.edit,
      value: () => guardWithLogin(
        context: context,
        callback: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => ImageCacheSizeProvider(
              size: cacheSize,
              child: PostEditPage(post: post),
            ),
          ),
        ),
        error: 'You must be logged in to edit posts!',
      ),
    ),
    PopupMenuTile(
      title: context.tr('Comment'),
      icon: Icons.comment,
      value: () => guardWithLogin(
        context: context,
        callback: () => writeComment(context: context, postId: post.id),
        error: 'You must be logged in to comment!',
      ),
    ),
    PopupMenuTile(
      title: context.tr('Report'),
      icon: Icons.report,
      value: () => guardWithLogin(
        context: context,
        callback: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => PostReportScreen(post: post)),
        ),
        error: 'You must be logged in to report posts!',
      ),
    ),
    PopupMenuTile(
      title: context.tr('Flag'),
      icon: Icons.flag,
      value: () => guardWithLogin(
        context: context,
        callback: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => PostFlagScreen(post: post)),
        ),
        error: 'You must be logged in to flag posts!',
      ),
    ),
  ];
}

/// §1055: post options as a bottom sheet from the page
/// context — the tile-anchored PopupMenuButton sometimes
/// died opening with "Bad state: RenderBox was not laid
/// out: RenderFractionalTranslation" and replaced the whole
/// grid body with the error card (Okami, 2026-12-25 22:00
/// CST, tag:furry grid; same death as Downloads §533).
/// The sheet needs no tile anchor: a masonry tile resizing
/// as its image aspect resolves, or recycling under the
/// tap, can no longer take the menu (or the body) down.
/// Same actions, same order, divider kept.
Future<void> showPostOptionsSheet(
  BuildContext context,
  Post post, {
  bool userActions = true,
}) {
  final List<PopupMenuItem<VoidCallback>> user = userActions
      ? postMenuUserActions(context, post)
      : const [];
  final List<PopupMenuEntry<VoidCallback>> entries = [
    ...postMenuPostActions(context, post),
    if (user.isNotEmpty) ...[const PopupMenuDivider(), ...user],
  ];
  return showPopupEntriesSheet(context, entries);
}

/// §1055: render popup-menu entries as a bottom sheet
/// (see [showPostOptionsSheet]). Tapping an entry closes
/// the sheet first, then runs its action, exactly like
/// selecting from the anchored menu did.
Future<void> showPopupEntriesSheet(
  BuildContext context,
  List<PopupMenuEntry<VoidCallback>> entries,
) async {
  final VoidCallback? action = await showModalBottomSheet<VoidCallback>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final PopupMenuEntry<VoidCallback> entry in entries)
              if (entry is PopupMenuDivider)
                const Divider(height: 1)
              else if (entry is PopupMenuTile<VoidCallback>)
                ListTile(
                  leading: Icon(entry.icon),
                  title: Text(entry.title),
                  onTap: () => Navigator.pop(sheetContext, entry.value),
                ),
          ],
        ),
      ),
    ),
  );
  action?.call();
}
