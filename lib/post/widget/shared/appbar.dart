import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/flag/flag.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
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
      PopupMenuTile(value: creator.onEdit, title: 'Edit', icon: Icons.edit),
      if (creator.onDelete != null)
        PopupMenuTile(
          value: creator.onDelete!,
          title: 'Delete',
          icon: Icons.delete,
        ),
    ],
    if (shareUrl != null) ...[
      PopupMenuTile(
        value: () async => Share.text(context, shareUrl),
        title: 'Share',
        icon: Icons.share,
      ),
      PopupMenuTile(
        value: () async => Share.content(
          context,
          export: true,
          title: creator == null ? 'Post #${post.id}' : 'Creator work',
          url: shareUrl,
        ),
        title: 'Export',
        icon: Icons.file_download_outlined,
      ),
    ],
    if (creator == null && post.file != null)
      PopupMenuTile(
        value: () => postDownloadingNotification(context, {post}),
        title: 'Download',
        icon: Icons.file_download,
      ),
    // §399: still images can become the background.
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
        title: 'Set as background',
        icon: Icons.wallpaper_outlined,
      ),
    if (shareUrl != null)
      PopupMenuTile(
        value: () async => launch(shareUrl),
        title: 'Browse',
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
        title: 'Copy URL',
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
      title: 'Edit',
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
      title: 'Comment',
      icon: Icons.comment,
      value: () => guardWithLogin(
        context: context,
        callback: () => writeComment(context: context, postId: post.id),
        error: 'You must be logged in to comment!',
      ),
    ),
    PopupMenuTile(
      title: 'Report',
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
      title: 'Flag',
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
