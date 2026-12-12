import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

enum PostImageSize { preview, sample, file }

/// Size a grid/pool tile actually loads (§138): sources
/// with only a thumbnail and the full file (F-List
/// charthumb/charimage) set sample = file, so the grid
/// downloaded and decoded every full image and the app
/// stuttered scrolling Gallery. The real thumbnail
/// stands in; detail/reader keep sample/file as before.
PostImageSize gridPostImageSize(PostSummary post, PostImageSize requested) {
  if (requested == PostImageSize.sample &&
      post.sample != null &&
      post.sample == post.file &&
      post.preview != null &&
      post.preview != post.file) {
    return PostImageSize.preview;
  }
  return requested;
}

/// Read-down tier for pool/Gallery pages (§141): sample is
/// enough at display width; a cropped `-mini` sample (the
/// Tailspace thumbnail) is not a page, so those keep file.
/// Unlike the grid, sample == file stays sample: reading a
/// page needs the real image, disk-cached and keep-alive.
PostImageSize postComicReadDownSize(PostSummary post) {
  final String? sample = post.sample;
  if (sample == null || sample.contains('-mini')) {
    return PostImageSize.file;
  }
  return PostImageSize.sample;
}

Future<void> preloadPostImage({
  required BuildContext context,
  required Post post,
  required PostImageSize size,
}) async {
  String? url = switch (size) {
    PostImageSize.preview => post.preview,
    PostImageSize.sample => post.sample,
    PostImageSize.file => post.file,
  };
  if (post.type != PostType.image) return;
  if (url == null) return;
  final manager = context.read<BaseCacheManager>();
  await precacheImage(
    CachedNetworkImageProvider(
      url,
      headers: mediaHttpHeaders(url),
      cacheManager: manager,
    ),
    context,
    onError: (error, stack) {},
  );
}

Future<void> preloadPostImages({
  required BuildContext context,
  required int index,
  required List<Post> posts,
  required PostImageSize size,
  int reach = 1,
}) async {
  for (int i = -(reach + 1); i < reach; i++) {
    int target = index + 1 + i;
    if (0 <= target && target < posts.length) {
      Post post = posts[target];
      if (post.type == PostType.image && post.file != null) {
        if (!context.mounted) return;
        await preloadPostImage(context: context, post: post, size: size);
      }
    }
  }
}
