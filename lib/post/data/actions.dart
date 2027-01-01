import 'dart:convert';

import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// §1367 (Okami, 2027-01-01 10:22 CST, Android build
/// §1344-§1351): FurAffinity list figures carry no tags
/// (detail fills them), so a plain-tag follow search
/// returned 72 tagless posts, FollowSync assignment by
/// hasTag never landed, every post was a leftover, the
/// follow never marked updated and the sync re-burst
/// the same Dio-503/hidden-ok search every second.
/// Yerf/Pixiv/Reddit/anthro.art list partials are
/// tagless the same way. A plain single-tag search is
/// itself the provenance: stamp that tag on tagless
/// results only (colon/spaced/OR queries never stamp,
/// tagged posts never rewritten; detail fetch still
/// replaces the partial with the real tags).
Post stampPlainSearchTag(
  Post post,
  String query, {
  bool allowTagged = false,
}) {
  final String tag = query.trim().toLowerCase();
  if (tag.isEmpty ||
      tag.contains(' ') ||
      tag.contains(':') ||
      tag.contains('~') ||
      tag.contains('#') ||
      tag.contains('*') ||
      (!allowTagged && post.allTags.isNotEmpty) ||
      post.hasTag(tag)) {
    return post;
  }
  // §1377: Philomena canonicalizes an alias search to
  // the real tag, so the returned posts do not carry
  // the followed alias name and FollowSync counted
  // them all as leftovers (Derpibooru leftover 24).
  // The per-subscription search is the provenance:
  // stamp the followed plain tag beside the real
  // tags (detail fetch still replaces the partial).
  return post.copyWith(
    tags: {
      ...post.tags,
      'general': [...?post.tags['general'], tag],
    },
  );
}

extension PostTagging on PostSummary {
  bool hasTag(String tag) {
    if (tag.trim().isEmpty) return false;

    if (tag.contains(':')) {
      String identifier = tag.split(':')[0];
      String value = tag.split(':')[1];
      switch (identifier) {
        case 'id':
          return id == int.tryParse(value);
        case 'rating':
          return rating == Rating.values.asNameMap()[value] ||
              value == rating.title.toLowerCase();
        case 'type':
          return ext.toLowerCase() == value.toLowerCase();
        case 'width':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(width);
        case 'height':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(height);
        case 'filesize':
          NumberRange? range = NumberRange.tryParse(_sizeToBytes(value));
          if (range == null) return false;
          return range.has(size);
        case 'score':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(score);
        case 'favcount':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(favCount);
        case 'fav':
          return isFavorited;
        case 'status':
          return switch (value) {
            'deleted' => isDeleted,
            _ => false,
          };
        case 'uploader':
        case 'user':
          if (value.startsWith('!')) {
            return uploaderId == int.tryParse(value.substring(1));
          }
          // Block used to store `user:<numeric id>` (the profile
          // menu's form) while this matched only the uploader
          // name, so a blocked Pixiv user — numeric id, display
          // name — never matched and their works kept showing
          // (Okami 2026-12-12). A numeric value matches the
          // uploader id too, which also heals blocks already
          // saved in that form; the canonical form written now
          // is `user:!<id>`.
          // Names with spaces block as `user:foo_bar` while
          // the uploader name keeps its spaces (E-Hentai
          // §259): compare both forms normalized.
          String norm(String? text) =>
              (text ?? '').toLowerCase().replaceAll('_', ' ').trim();
          return norm(uploaderName) == norm(value) ||
              allTags.contains('user:${value.toLowerCase()}') ||
              allTags.contains('uploader:${value.toLowerCase()}') ||
              (uploaderId > 0 && uploaderId == int.tryParse(value));
        case 'userid':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(uploaderId);
        case 'username':
          return uploaderName?.toLowerCase() == value;
        case 'kink':
        case 'custom_fetish':
        case 'gender':
        case 'sexuality':
        case 'orientation':
          // F-List profile fields: the search form is
          // `custom_fetish:(Underage, Characters)` while the
          // post tag is the normalized `underage_characters`
          // (same normalization as the detail chips), so a
          // Block saved in either form matches (Okami
          // 2026-12-12).
          return allTags.contains(customHostNormalizeTag(value)) ||
              allTags.contains(tag.toLowerCase());
        case 'pool':
          return pools?.contains(int.tryParse(value)) ?? false;
        case 'tagcount':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(allTags.length);
      }
    }

    if (tag.contains('*')) {
      final RegExp pattern = RegExp(
        '^${RegExp.escape(tag.toLowerCase()).replaceAll(r'\*', '.*')}\$',
      );
      return allTags.any(pattern.hasMatch);
    }

    // §1366 (Okami, 2027-01-01 10:11 CST): Philomena
    // tags keep spaces (`mind control`) while a follow
    // stores the e621 form (`mind_control`), so the
    // exact match never landed, every merged post was
    // a FollowSync leftover, and the sync re-burst the
    // same searches into 429/501. Compare both forms
    // normalized, as the user: branch already does.
    String norm(String text) => text.toLowerCase().replaceAll('_', ' ').trim();
    final String wanted = norm(tag);
    return allTags.any((candidate) => norm(candidate) == wanted);
  }
}

final RegExp _sizeUnit = RegExp(
  r'(\d+(?:\.\d+)?)\s*(kb|mb|b)',
  caseSensitive: false,
);

/// Rewrites the units in a filesize expression into plain byte counts.
String _sizeToBytes(String value) => value.replaceAllMapped(_sizeUnit, (match) {
  final double number = double.parse(match.group(1)!);
  final int factor = switch (match.group(2)!.toLowerCase()) {
    'kb' => 1024,
    'mb' => 1048576,
    _ => 1,
  };
  return (number * factor).truncate().toString();
});

final RegExp _tagPrefix = RegExp(r'^[~-]+');

extension PostDenying on PostSummary {
  bool isDeniedBy(List<String> denylist) =>
      getDeniers(denylist).iterator.moveNext();

  Iterable<String> getDeniers(List<String> denylist) sync* {
    for (String line in denylist) {
      line = line.trim().toLowerCase();
      if (line.isEmpty || line.startsWith('#')) continue;

      line = line.replaceFirst(RegExp(r' #.*$'), '').trim();
      if (line.isEmpty) continue;

      bool pass = true;
      bool isOptional = false;
      bool hasOptional = false;

      // Parenthesized values stay one token, so a denylist
      // entry `custom_fetish:(Underage, Characters)` is a
      // single tag, not two half-tags that never match.
      for (String tag in splitTagTokens(line)) {
        if (tag.isEmpty) continue;

        bool optional = false;
        bool inverted = false;

        final String? prefix = _tagPrefix.stringMatch(tag);
        if (prefix != null) {
          optional = prefix.contains('~');
          inverted = prefix.contains('-');
          tag = tag.substring(prefix.length);
        }

        if (tag.isEmpty) continue;

        bool matches = hasTag(tag);

        if (inverted) {
          matches = !matches;
        }

        if (optional) {
          isOptional = true;
          if (matches) {
            hasOptional = true;
          }
        } else {
          if (!matches) {
            pass = false;
            break;
          }
        }
      }

      if (pass && isOptional) {
        pass = hasOptional;
      }

      if (!pass) continue;

      yield line;
    }
  }
}

enum PostType { image, video, audio, unsupported }

extension PostTyping on PostSummary {
  /// Finite aspect ratio: list partials can carry 0x0, and
  /// 0/0 = NaN poisoned image display sizes (log evidence
  /// 2026-12-09: Infinity/NaN toInt in ImageSizeInfo).
  double get safeAspectRatio => width > 0 && height > 0 ? width / height : 1;

  /// §672: masonry tile aspect. Unknown dimensions (Pixiv
  /// novels and other cover-only partials carry 0x0) must
  /// never reach AspectRatio as height/width = NaN: one NaN
  /// tile poisoned the whole masonry layout on Pixiv Home
  /// All (single half-width column, black right side, scroll
  /// ending on a cut tile with no pagination trigger,
  /// Okami 2026-12-17). Fallback is the standard tile ratio;
  /// extreme real ratios clamp so one tall/wide work cannot
  /// unbalance the columns either.
  double get gridAspectRatio =>
      width > 0 && height > 0 ? safeAspectRatio.clamp(0.45, 2.2) : 1 / 1.2;

  PostType get type {
    switch (ext) {
      case 'mp4':
      case 'webm':
      case 'm3u8':
        if (PlatformCapabilities.hasVideos) {
          return PostType.video;
        }
        return PostType.unsupported;
      case 'mp3':
      case 'ogg':
      case 'oga':
      case 'opus':
      case 'wav':
      case 'flac':
      case 'm4a':
      case 'aac':
        // Music (SoFurry/FA audio submissions): played by the
        // same media_kit player as video, cover as the visual.
        if (PlatformCapabilities.hasVideos) {
          return PostType.audio;
        }
        return PostType.unsupported;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
      case 'webp':
      case 'bmp':
      case 'avif':
      // Writing/text posts carry a cover image as preview.
      case 'txt':
      // Pixiv ugoira plays its frames in the viewer, not
      // through media_kit, so the detail stays image-typed;
      // contentType below files it under Video.
      case 'ugoira':
        return PostType.image;
      default:
        // Flash (swf), 3D viewers (glb/gltf/obj/stl/fbx),
        // PDF and anything else complex: never rendered
        // in-app; thumbnail + planet corner, opens in the
        // browser / external viewer.
        return PostType.unsupported;
    }
  }
}

/// Gallery content-type filter (Okami, 2026-12-08): All,
/// image, video, music, reading, web content.
enum GalleryContentType { all, image, video, music, reading, web }

extension PostContentType on PostSummary {
  GalleryContentType get contentType {
    if (ext == 'txt') return GalleryContentType.reading;
    if (ext == 'ugoira' ||
        allTags.any((tag) => tag.toLowerCase() == 'ugoira')) {
      return GalleryContentType.video;
    }
    // Animated GIFs belong to the existing Video category,
    // while PostType stays image so the image viewer plays
    // the animation instead of handing it to the video player.
    // Yerf's frozen archive GIFs are still images, not videos.
    if (ext == 'gif') {
      final bool yerf = [
        file,
        sample,
        preview,
      ].any((url) => url != null && isYerfHost(url));
      return yerf ? GalleryContentType.image : GalleryContentType.video;
    }
    return switch (type) {
      PostType.image => GalleryContentType.image,
      PostType.video => GalleryContentType.video,
      PostType.audio => GalleryContentType.music,
      PostType.unsupported => GalleryContentType.web,
    };
  }

  bool matchesContentType(GalleryContentType filter) =>
      filter == GalleryContentType.all || contentType == filter;
}

/// §672: Gallery chip visibility. All mixes image/reading/
/// music/web but never Video (video lives in its own chip;
/// §653 category rule, reaffirmed on Pixiv Home All where
/// ugoira leaked in). Other chips stay exact.
bool postVisibleInGallery(PostSummary post, GalleryContentType filter) =>
    filter == GalleryContentType.all
    ? post.contentType != GalleryContentType.video
    : post.matchesContentType(filter);

extension PostVideoPlaying on Post {
  VideoPlayer? getVideo(BuildContext context) {
    // §685: an embed/episode page (Hanime episode, Twitch
    // live…) is HTML for the embedded viewer, never a
    // native player — detail/fullscreen/bar all share
    // this guard, so none of them hands the page to mpv.
    if (file != null && isEmbedPlayerUrl(file!)) return null;
    if ((type == PostType.video || type == PostType.audio) && file != null) {
      // An inactive subtree holds no player, so that a stack of post routes
      // cannot pin one video each.
      if (!TickerMode.valuesOf(context).enabled) return null;

      VideoService service = context.watch<VideoService>();
      Settings settings = context.watch<Settings>();

      VideoResolution target = settings.videoResolution.value;
      String closestUrl = file!;
      int? closestDifference;

      // maybe move this logic into the VideoService
      if (variants != null && variants!.isNotEmpty) {
        for (final MapEntry(:key, :value) in variants!.entries) {
          if (value == null) continue;
          if (!value.endsWith('mp4') &&
              !value.endsWith('webm') &&
              !value.endsWith('m3u8')) {
            continue;
          }
          final dimensions = key.split('x').map(int.parse).toList();
          final pixelSize = dimensions[0] * dimensions[1];
          final difference = (target.pixels - pixelSize).abs();

          if (closestDifference == null || difference < closestDifference) {
            closestDifference = difference;
            closestUrl = value;
          }
        }
      }

      // §438: a synthetic radio/streaming detail (negative
      // id, radio/streaming tag) is a live stream, never a
      // looping file fragment. §701: Streaming alone is
      // not live — a Nextcloud/WebDAV mp4 filed under
      // Streaming is a finite file with seek; only the
      // radio/live tags mark a live detail.
      final bool live =
          id < 0 &&
          ((tags['general'] ?? const []).contains('radio') ||
              (tags['general'] ?? const []).contains('live'));
      return service.getVideo(closestUrl, live: live);
    }
    return null;
  }
}

extension PostDownloading on Post {
  String get downloadFileName {
    final String file = '$id.$ext';
    final List<String> artists = filterArtists(tags['artist'] ?? const []);
    if (artists.isEmpty) return file;
    final String named = '${artists.join(', ')} - $file';
    if (utf8.encode(named).length > 255) return file;
    return named;
  }
}

extension PostLinking on Post {
  static String getPostLink(int id) => '/posts/$id';

  String get link => getPostLink(id);
}

extension PostVoting on Post {
  Post withVote({required bool upvote, required bool replace}) {
    final result = applyVote(
      score: score,
      vote: vote,
      upvote: upvote,
      replace: replace,
    );
    return copyWith(score: result.score, vote: result.vote);
  }
}
