import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

enum PostImageSize { preview, sample, file }

/// True when a source serves only a small thumbnail and
/// the full file (F-List charthumb/charimage), so sample
/// is the file itself. §138 made grid/pool tiles load the
/// charthumb alone and they came out blurry at tile size
/// (Okami, 2026-12-12 §145): F-List serves no intermediate
/// size, so the tile loads the sample again — decoded at
/// the tile cache size, never full resolution — with the
/// charthumb as the low-res placeholder while it arrives.
bool postSampleIsFile(PostSummary post) =>
    post.sample != null &&
    post.sample == post.file &&
    post.preview != null &&
    post.preview != post.file;

/// Detail tier (§268): a two-tier source whose sample is
/// only its thumbnail (sample == preview, file distinct —
/// user JSON galleries) shows the file in detail, with the
/// thumbnail bridging; every other source keeps sample.
PostImageSize postDetailImageSize(PostSummary post) =>
    post.sample != null &&
        post.sample == post.preview &&
        post.file != null &&
        post.file != post.sample
    ? PostImageSize.file
    : PostImageSize.sample;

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
      resolveMediaUrl(url),
      cacheKey: url,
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
