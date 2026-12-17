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
  // §556: a FurAffinity list post's sample is its gallery
  // thumbnail, whose list dimensions are the cropped
  // display box (height capped at 200), not the page's:
  // the pool reader painted that thumb inside a box of the
  // cropped aspect and the page never adapted to the
  // width. The file tier paints the @600 detail thumb at
  // the page's real aspect, full width, like sideways.
  if (post.file == null && furAffinityDetailThumbUrl(sample) != null) {
    return PostImageSize.file;
  }
  return PostImageSize.sample;
}

/// The FurAffinity detail-size thumb (`@600`) for a list
/// thumbnail URL, or null when [url] is not one.
String? furAffinityDetailThumbUrl(String? url) {
  if (url == null) return null;
  final RegExpMatch? match = RegExp(
    r'^(https://t\.furaffinity\.net/\d+)@\d+(-\d+\.[a-zA-Z]+(?:\?.*)?)$',
  ).firstMatch(url);
  return match == null ? null : '${match.group(1)}@600${match.group(2)}';
}

/// The URL a post image actually paints at [size] (§556):
/// one definition for the painter and for anything probing
/// the painted image's aspect, so the two never drift —
/// a FurAffinity list post has no file URL, only its thumb
/// as sample/preview, and the file tier paints the same
/// thumb at the detail size @600.
String? postImageDisplayUrl(PostSummary post, PostImageSize size) =>
    switch (size) {
      PostImageSize.preview => post.preview ?? post.sample ?? post.file,
      PostImageSize.sample => post.sample ?? post.file ?? post.preview,
      PostImageSize.file =>
        post.file ??
            furAffinityDetailThumbUrl(post.sample ?? post.preview) ??
            post.sample ??
            post.preview,
    };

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
      cacheKey: mediaCacheKeyForUrl(url),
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
