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
  final Map<String, Object?> meta = download.metadata;
  String metaText(String key) => meta[key]?.toString().trim() ?? '';
  final String directUrl = metaText('direct_url');
  final String ext = metaText('ext').isNotEmpty
      ? metaText('ext').toLowerCase()
      : _extOf(
          download.filePath.isNotEmpty
              ? download.filePath
              : directUrl.isNotEmpty
              ? directUrl
              : download.url,
        );
  // §507: Music / Video rows record media_kind instead of
  // an extension (their URL is the post page), so the kind
  // must not depend on parsing an ext out of that page.
  final PlaylistMediaKind? kind = _audioExts.contains(ext)
      ? PlaylistMediaKind.audio
      : _videoExts.contains(ext)
      ? PlaylistMediaKind.video
      : switch (metaText('media_kind').toLowerCase()) {
          'video' => PlaylistMediaKind.video,
          'audio' || 'music' => PlaylistMediaKind.audio,
          _ => null,
        };
  if (kind == null) return null;
  final int? postId = (meta['post_id'] as num?)?.toInt();
  final String title = download.title.trim().isEmpty
      ? 'Downloaded ${kind.name}'
      : download.title.trim();
  final String sourceKindName = metaText('source_kind').toLowerCase();
  final PlaylistSourceKind sourceKind = postId != null
      ? PlaylistSourceKind.gallery
      : switch (sourceKindName) {
          'file' => PlaylistSourceKind.file,
          'radio' => PlaylistSourceKind.radio,
          'podcast' => PlaylistSourceKind.podcast,
          'streaming' => PlaylistSourceKind.streaming,
          'gallery' => PlaylistSourceKind.gallery,
          _ =>
            download.filePath.isNotEmpty &&
                    !download.filePath.startsWith('http')
                ? PlaylistSourceKind.file
                : PlaylistSourceKind.link,
        };
  // Tags were recorded as a joined string, a list, or the
  // post's tag groups; keep them for the Gallery detail.
  final Set<String> tags = <String>{'downloaded'};
  void addTags(Object? value) {
    switch (value) {
      case final String text:
        tags.addAll(
          text
              .split(RegExp(r'[,\n]'))
              .map((tag) => tag.trim())
              .where((tag) => tag.isNotEmpty),
        );
      case final List<Object?> list:
        for (final Object? entry in list) {
          addTags(entry);
        }
      case final Map<Object?, Object?> map:
        for (final Object? entry in map.values) {
          addTags(entry);
        }
      default:
        break;
    }
  }

  addTags(meta['tags']);
  return PlaylistItem(
    title: title,
    mediaKind: kind,
    sourceKind: sourceKind,
    artist: metaText('artist').isNotEmpty
        ? metaText('artist')
        : metaText('uploader'),
    sourceHost: download.source,
    sourcePostId: postId,
    url: metaText('post_url').isNotEmpty ? metaText('post_url') : download.url,
    // §404: a downloaded song/video plays from the local
    // file already on disk; the remote URL was only the
    // fallback and re-stalled on hotlink-protected CDNs
    // (SoFurry) even though the download had succeeded.
    // §507: with no local file, the recorded direct media
    // URL plays, never the post page.
    filePath:
        download.filePath.startsWith('content://') ||
            download.filePath.startsWith('/') ||
            download.filePath.startsWith('http')
        ? download.filePath
        : directUrl.isNotEmpty
        ? directUrl
        : download.url,
    // §524: same thumbnail chain as the Downloads detail
    // (image_url/sample_url/cover_path/thumbnail_url), so
    // the Multimedia item and its playback bar show the
    // song's cover too.
    thumbnailUrl: [
      download.imageUrl,
      metaText('sample_url'),
      metaText('thumbnail_url'),
      metaText('thumbnail'),
    ].firstWhere((value) => value.isNotEmpty, orElse: () => ''),
    coverPath: metaText('cover_path'),
    nsfw: download.nsfw,
    tags: tags.toList(),
    createdAt: download.createdAt,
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
  for (final StudioDownload raw in downloads) {
    // §668: SAF music/video rows resolve file_dir+name
    // to the child document URI, never the bare name.
    final StudioDownload download = await downloadWithResolvedLocalFile(raw);
    final PlaylistItem? item = downloadedMediaPlaylistItem(download);
    if (item == null || alreadyThere(item)) continue;
    await playlist.addItem(item);
    existing.add(item);
    added++;
  }
  return added;
}
