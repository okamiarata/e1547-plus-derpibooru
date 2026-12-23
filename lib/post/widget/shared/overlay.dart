import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

IconData _postUnavailableIcon(BuildContext context) =>
    context.watch<Client>().hasLogin ? Icons.hide_image_outlined : Icons.lock;

const IconData _postDeletedIcon = Icons.delete;

/// FurAffinity list items have no full file URL by design: the
/// thumbnail in `sample`/`preview` is the image to show until the
/// detail fetch fills `file`. §926 (Okami 2026-12-22 22:34 CST):
/// Newgrounds movie cards joined that shape in §925 (cover-only
/// partial, `file` null, ext mp4) and every Video tile painted
/// the hide-image icon over its cover, because only FurAffinity
/// was exempt — audio escaped by type, games/art carry a file.
/// Other sources use `file == null` for censored or text-only
/// posts, so this bypass stays deliberately host-specific
/// rather than generic thumbnail presence.
bool _hasCoverOnlyThumbnail(BuildContext context, PostSummary post) {
  final String host = context.watch<Client>().host;
  return (isFurAffinityHost(host) || isNewgroundsHost(host)) &&
      ((post.sample?.isNotEmpty ?? false) ||
          (post.preview?.isNotEmpty ?? false));
}

IconData? postFileIcon(BuildContext context, PostSummary post) {
  if (post.isDeleted) return _postDeletedIcon;
  // Reading/audio posts legitimately have no image file:
  // their tile shows cover -> author profile -> source icon,
  // never the unavailable/broken-image placeholder.
  if (post.ext == 'txt' ||
      post.type == PostType.audio ||
      post.type == PostType.unsupported) {
    return null;
  }
  if (post.file == null) {
    return _hasCoverOnlyThumbnail(context, post)
        ? null
        : _postUnavailableIcon(context);
  }
  return null;
}

class PostImageOverlay extends StatelessWidget {
  const PostImageOverlay({
    super.key,
    required this.post,
    required this.builder,
  });

  final Post post;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    if (post.file == null) {
      if (post.isDeleted) {
        return IconMessage(
          title: Text(context.tr('Post was deleted')),
          icon: Icon(_postDeletedIcon),
        );
      }

      if (!_hasCoverOnlyThumbnail(context, post)) {
        // A text-only post (DeviantArt/SoFurry/FurAffinity
        // reading, Bluesky/Twitter/Reddit) is not unavailable:
        // it simply has no image file. Show its cover/profile/
        // source visual; the text itself is in the description
        // and Read flow below.
        if (post.ext == 'txt' ||
            post.type == PostType.audio ||
            post.type == PostType.unsupported) {
          return builder(context);
        }
        return IconMessage(
          title: Text(context.tr('Post is unavailable')),
          icon: Icon(_postUnavailableIcon(context)),
        );
      }
    }

    PostFilter? filter = context.watch<PostFilter?>();
    if ((filter?.denies(post) ?? false) && !post.isFavorited) {
      return IconMessage(
        title: Text(context.tr('Post is blacklisted')),
        icon: Icon(Icons.block),
      );
    }

    // Web/Flash/3D posts show their cover with the planet
    // sign; the detail actions carry the Open-in-browser
    // button. Never a bare unsupported message over black.

    return builder(context);
  }
}
