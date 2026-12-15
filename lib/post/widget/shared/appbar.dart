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
  return [
    PopupMenuTile(
      value: () async => Share.text(
        context,
        postPageUrl(post: post, host: context.read<Client>().identity.host),
      ),
      title: 'Share',
      icon: Icons.share,
    ),
    PopupMenuTile(
      value: () async => Share.content(
        context,
        export: true,
        title: 'Post #${post.id}',
        url: postPageUrl(
          post: post,
          host: context.read<Client>().identity.host,
        ),
      ),
      title: 'Export',
      icon: Icons.file_download_outlined,
    ),
    if (post.file != null)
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
    PopupMenuTile(
      value: () async => launch(
        postPageUrl(post: post, host: context.read<Client>().identity.host),
      ),
      title: 'Browse',
      icon: Icons.open_in_browser,
    ),
    PopupMenuTile(
      value: () async {
        final String url = postPageUrl(
          post: post,
          host: context.read<Client>().identity.host,
        );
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
