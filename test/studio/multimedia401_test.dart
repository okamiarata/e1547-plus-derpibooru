import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§401 downloaded song/video maps to Multimedia, image does not', () {
    final PlaylistItem? song = downloadedMediaPlaylistItem(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'song.mp3',
        source: 'furaffinity.net',
        url: 'https://cdn.example.net/song.mp3',
        metadata: {'ext': 'mp3', 'post_id': 7, 'uploader': 'artist'},
      ),
    );
    expect(song?.mediaKind, PlaylistMediaKind.audio);
    expect(song?.sourcePostId, 7);
    final PlaylistItem? video = downloadedMediaPlaylistItem(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'clip.webm',
        url: 'https://cdn.example.net/clip.webm',
      ),
    );
    expect(video?.mediaKind, PlaylistMediaKind.video);
    expect(
      downloadedMediaPlaylistItem(
        const StudioDownload(
          category: DownloadCategory.posts,
          title: 'pic.png',
          url: 'https://cdn.example.net/pic.png',
        ),
      ),
      isNull,
    );
  });
}
