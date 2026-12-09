import 'package:flutter/material.dart';

/// Corner kind badge shared by Gallery/Creator/Fiction/Feeds
/// tiles (Okami, 2026-12-09): folder, image, video play,
/// audio music, PDF/EPUB book, any other file clip.
enum MediaKind { folder, image, video, audio, book, file }

IconData mediaKindIcon(MediaKind kind) => switch (kind) {
  MediaKind.folder => Icons.folder,
  MediaKind.image => Icons.image,
  MediaKind.video => Icons.play_arrow,
  MediaKind.audio => Icons.music_note,
  MediaKind.book => Icons.menu_book,
  MediaKind.file => Icons.attach_file,
};

MediaKind mediaKindForName(String? name) {
  final String path = (Uri.tryParse(name ?? '')?.path ?? name ?? '')
      .toLowerCase();
  String ext = path.contains('.') ? path.split('.').last : '';
  if (ext.length > 5) ext = '';
  return switch (ext) {
    'png' ||
    'jpg' ||
    'jpeg' ||
    'gif' ||
    'webp' ||
    'bmp' ||
    'avif' => MediaKind.image,
    'mp4' || 'webm' || 'mov' || 'mkv' || 'avi' => MediaKind.video,
    'mp3' || 'ogg' || 'wav' || 'flac' || 'm4a' || 'aac' => MediaKind.audio,
    'pdf' || 'epub' || 'txt' => MediaKind.book,
    _ => MediaKind.file,
  };
}

class MediaKindBadge extends StatelessWidget {
  const MediaKindBadge({super.key, required this.kind});

  final MediaKind kind;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ColoredBox(
      color: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Icon(mediaKindIcon(kind), color: Colors.white, size: 18),
      ),
    ),
  );
}
