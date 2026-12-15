import 'package:e1547/studio/data/playlist.dart';
import 'package:e1547/studio/data/task5.dart';

/// §401: downloaded music/video appears in Multimedia.
/// A Downloads row whose file is audio/video becomes a
/// Playlist item (Music/Video), deduped by Gallery post or
/// by file/URL, so downloading a song/video in Gallery and
/// opening Multimedia shows it there. Images/writings stay
/// only in Downloads.

const Set<String> _audioExts = {
  'mp3',
  'ogg',
  'oga',
  'opus',
  'wav',
  'flac',
  'm4a',
  'aac',
  'wma',
};
const Set<String> _videoExts = {
  'mp4',
  'webm',
  'mov',
  'mkv',
  'avi',
  'm4v',
  '3gp',
};

String _extOf(String value) {
  final String path = Uri.tryParse(value)?.path ?? value;
  final int dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return '';
  return path.substring(dot + 1).toLowerCase();
}

PlaylistItem? downloadedMediaPlaylistItem(StudioDownload download) {
  final String ext =
      (download.metadata['ext']?.toString().toLowerCase() ?? '').isNotEmpty
      ? download.metadata['ext'].toString().toLowerCase()
      : _extOf(download.url.isNotEmpty ? download.url : download.filePath);
  final PlaylistMediaKind? kind = _audioExts.contains(ext)
      ? PlaylistMediaKind.audio
      : _videoExts.contains(ext)
      ? PlaylistMediaKind.video
      : null;
  if (kind == null) return null;
  final int? postId = (download.metadata['post_id'] as num?)?.toInt();
  final String title = download.title.trim().isEmpty
      ? 'Downloaded ${kind.name}'
      : download.title.trim();
  return PlaylistItem(
    title: title,
    mediaKind: kind,
    sourceKind: postId != null
        ? PlaylistSourceKind.gallery
        : PlaylistSourceKind.link,
    artist: download.metadata['uploader']?.toString() ?? '',
    sourceHost: download.source,
    sourcePostId: postId,
    url: download.metadata['post_url']?.toString() ?? download.url,
    // §404: a downloaded song/video plays from the local
    // file already on disk; the remote URL was only the
    // fallback and re-stalled on hotlink-protected CDNs
    // (SoFurry) even though the download had succeeded.
    filePath: download.filePath.isNotEmpty ? download.filePath : download.url,
    thumbnailUrl:
        download.metadata['image_url']?.toString() ??
        download.metadata['sample_url']?.toString() ??
        '',
    nsfw: download.nsfw,
    tags: const ['downloaded'],
  );
}

/// Adds every downloaded audio/video not already in
/// Multimedia. Returns how many were added.
Future<int> syncDownloadedMediaToMultimedia({
  required PlaylistRepository playlist,
  required List<StudioDownload> downloads,
}) async {
  final List<PlaylistItem> existing = await playlist.allItems();
  bool alreadyThere(PlaylistItem item) => existing.any(
    (other) =>
        (item.sourcePostId != null &&
            other.sourcePostId == item.sourcePostId &&
            other.sourceHost == item.sourceHost) ||
        (item.filePath.isNotEmpty && other.filePath == item.filePath) ||
        (item.url.isNotEmpty && other.url == item.url),
  );
  int added = 0;
  for (final StudioDownload download in downloads) {
    final PlaylistItem? item = downloadedMediaPlaylistItem(download);
    if (item == null || alreadyThere(item)) continue;
    await playlist.addItem(item);
    existing.add(item);
    added++;
  }
  return added;
}
