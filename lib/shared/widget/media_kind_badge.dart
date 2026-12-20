import 'package:e1547/shared/data/l10n.dart';
import 'package:flutter/material.dart';

/// §726 (Okami 2026-12-19 20:05–20:06 CST): one LIVE
/// badge everywhere — Streaming cards, viewer and the
/// playback bar — in the app accent tone (the theme's
/// primary, whatever accent Okami picked), never the
/// grey chip on cards nor the red box on the bar.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          context.tr('LIVE'),
          maxLines: 1,
          softWrap: false,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: scheme.onPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

/// Bubble kind badge shared by Gallery/Creator/Fiction/Feeds
/// tiles (Okami, 2026-12-09; bubble form §570–§571, same
/// black circle as ElementTile/Pools, folders included):
/// folder, image, video play, audio music, PDF/EPUB book,
/// web planet, any other file clip.
enum MediaKind { folder, image, video, audio, book, web, file }

IconData mediaKindIcon(MediaKind kind) => switch (kind) {
  MediaKind.folder => Icons.folder,
  MediaKind.image => Icons.image,
  MediaKind.video => Icons.play_arrow,
  MediaKind.audio => Icons.music_note,
  MediaKind.book => Icons.menu_book,
  MediaKind.web => Icons.public,
  MediaKind.file => Icons.attach_file,
};

String _mediaExtension(String? name) {
  final String raw = (name ?? '').trim().toLowerCase();
  if (raw.isEmpty) return '';
  final String path = Uri.tryParse(raw)?.path ?? raw;
  final String last = path.split('/').last;
  final String ext = last.contains('.') ? last.split('.').last : last;
  return ext.length <= 5 ? ext : '';
}

MediaKind mediaKindForName(String? name) {
  return switch (_mediaExtension(name)) {
    'png' || 'jpg' || 'jpeg' || 'webp' || 'bmp' || 'avif' => MediaKind.image,
    'mp4' ||
    'webm' ||
    'mov' ||
    'mkv' ||
    'avi' ||
    'm3u8' ||
    'gif' ||
    'ugoira' => MediaKind.video,
    'mp3' ||
    'ogg' ||
    'oga' ||
    'opus' ||
    'wav' ||
    'flac' ||
    'm4a' ||
    'aac' => MediaKind.audio,
    'pdf' || 'epub' || 'txt' => MediaKind.book,
    'swf' ||
    'glb' ||
    'gltf' ||
    'obj' ||
    'stl' ||
    'fbx' ||
    'html' => MediaKind.web,
    _ => MediaKind.file,
  };
}

/// Classifies the first candidate that carries a recognizable
/// media type. This matters when a video post's thumbnail is a
/// JPG but its full file is MP4/WebM: checking only the cover
/// would hide the play sign.
/// §712: true when an image widget can paint this URL.
/// Known video/audio/book/web files are not paintable —
/// handing one to the image cache downloads the whole
/// media file just to fail decoding it (Rule34/Kurosearch
/// video tiles whose sample is the mp4 itself made the
/// Video grid stutter, Okami 2026-12-19). Extensionless
/// or signed URLs stay paintable: they are thumbnails
/// until proven otherwise.
bool mediaUrlIsPaintableImage(String? url) {
  if (url == null || url.isEmpty) return false;
  return switch (mediaKindForName(url)) {
    MediaKind.image || MediaKind.file => true,
    MediaKind.folder ||
    MediaKind.video ||
    MediaKind.audio ||
    MediaKind.book ||
    MediaKind.web => _mediaExtension(url) == 'gif',
  };
}

MediaKind mediaKindForNames(Iterable<String?> names) {
  MediaKind fallback = MediaKind.file;
  for (final String? name in names) {
    final MediaKind kind = mediaKindForName(name);
    if (kind == MediaKind.video ||
        kind == MediaKind.audio ||
        kind == MediaKind.book ||
        kind == MediaKind.web) {
      return kind;
    }
    if (kind == MediaKind.image) fallback = kind;
  }
  return fallback;
}

class MediaKindBadge extends StatelessWidget {
  const MediaKindBadge({super.key, required this.kind});

  final MediaKind kind;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      padding: const EdgeInsets.all(6),
      decoration: const BoxDecoration(
        color: Colors.black45,
        shape: BoxShape.circle,
      ),
      child: Icon(mediaKindIcon(kind), color: Colors.white, size: 18),
    ),
  );
}

/// Shared thumbnail/page overlay: the kind badge stays in the
/// bubble and, for large reader pages, a video also gets a
/// centered play sign before it is selected. The overlay never
/// intercepts taps, so the existing tile/page tap is unchanged.
class MediaKindOverlay extends StatelessWidget {
  const MediaKindOverlay({
    super.key,
    required this.kind,
    required this.child,
    this.prominentVideo = false,
    this.showBadge = true,
  });

  final MediaKind kind;
  final Widget child;
  final bool prominentVideo;
  final bool showBadge;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      child,
      if (showBadge)
        Positioned(top: 4, right: 4, child: MediaKindBadge(kind: kind)),
      if (prominentVideo && kind == MediaKind.video)
        const Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: Material(
                color: Colors.black38,
                shape: CircleBorder(),
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: Icon(Icons.play_arrow, color: Colors.white, size: 54),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Folder/comic card caption: title and marks (NSFW/AI) stay
/// in the default text color; only the files/subfolders
/// counts take the active theme accent (Okami, 2026-12-09).
class FolderCountsText extends StatelessWidget {
  const FolderCountsText({
    super.key,
    required this.title,
    required this.fileCount,
    required this.subfolderCount,
    this.suffix = '',
    this.countsOnly = false,
    this.onStrip = false,
  });

  final String title;
  final int fileCount;
  final int subfolderCount;

  /// Marks after the counts, e.g. ' · NSFW · AI'.
  final String suffix;

  /// §588: counts line alone, for the ElementTile strip
  /// (the tile already paints the title above it).
  final bool countsOnly;

  /// §588: on the translucent strip the title/suffix go
  /// white; the counts keep the theme accent.
  final bool onStrip;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        if (!countsOnly)
          TextSpan(
            text: '$title\n',
            style: onStrip ? const TextStyle(color: Colors.white) : null,
          ),
        TextSpan(
          text: '$fileCount files · $subfolderCount subfolders',
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontSize: onStrip ? 12 : null,
          ),
        ),
        if (suffix.isNotEmpty)
          TextSpan(
            text: suffix,
            style: onStrip
                ? const TextStyle(color: Colors.white70, fontSize: 12)
                : null,
          ),
      ],
    ),
    // §593: on the strip the counts stay on one line.
    maxLines: countsOnly && onStrip ? 1 : 3,
    overflow: TextOverflow.ellipsis,
  );
}
