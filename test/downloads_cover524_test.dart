import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §524: a downloaded song's thumbnail recorded under any
/// metadata key feeds the Gallery detail cover and the
/// playback bar (preview/sample), and the Multimedia item.
void main() {
  StudioDownload song(Map<String, Object?> meta) => StudioDownload(
    category: DownloadCategory.musicVideo,
    title: 'Song',
    source: 'example.com',
    url: 'https://example.com/song',
    filePath: '/tmp/song.mp3',
    metadata: {'media_kind': 'audio', 'ext': 'mp3', ...meta},
  );

  test('§524 cover chain reaches post preview and playlist item', () {
    for (final String key in [
      'image_url',
      'sample_url',
      'cover_path',
      'thumbnail_url',
    ]) {
      final StudioDownload d = song({key: 'https://example.com/cover.jpg'});
      expect(downloadCover(d), 'https://example.com/cover.jpg', reason: key);
      final post = downloadGalleryPost(d);
      expect(post?.preview, 'https://example.com/cover.jpg', reason: key);
      expect(post?.sample, 'https://example.com/cover.jpg', reason: key);
      final item = downloadedMediaPlaylistItem(d);
      expect(
        item?.thumbnailUrl.isNotEmpty == true ||
            item?.coverPath.isNotEmpty == true,
        isTrue,
        reason: key,
      );
    }
    // No recorded thumbnail: null, embedded cover resolves
    // on open instead of a fake image.
    expect(downloadCover(song({})), isNull);
    expect(downloadGalleryPost(song({}))?.preview, isNull);
  });
}
