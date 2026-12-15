import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/video.dart';

/// §404 Multimedia player: a SoFurry import stalled in
/// loading forever (bare libmpv request, no Referer, no
/// timeout, no honest error) and the top open button sent
/// the post to the browser instead of the internal Gallery.
void main() {
  player405();
  creator407();
  test('§404 SoFurry files carry the sofurry.com Referer', () {
    expect(
      mediaHttpHeaders('https://sofurryfiles.com/std/content/pkmn.mp3'),
      containsPair('Referer', 'https://sofurry.com/'),
    );
    expect(
      mediaHttpHeaders('https://cdn.sofurryfiles.com/x/song.mp3'),
      containsPair('Referer', 'https://sofurry.com/'),
    );
    expect(mediaHttpHeaders('https://example.com/song.mp3'), isNull);
  });

  test('§404 downloaded media plays from the local file', () {
    final PlaylistItem? item = downloadedMediaPlaylistItem(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'Pokemon song',
        source: 'sofurry.com',
        url: 'https://sofurryfiles.com/std/content/pkmn.mp3',
        filePath: '/data/downloads/pkmn.mp3',
        metadata: {'ext': 'mp3', 'post_url': 'https://sofurry.com/s/abc'},
      ),
    );
    expect(item, isNotNull);
    expect(item!.playableUrl, '/data/downloads/pkmn.mp3');
    expect(item.url, 'https://sofurry.com/s/abc');
  });

  test('§404 a stalled web load fails honestly on timeout', () async {
    final VideoPlayer player = VideoPlayer(
      platformPlayer: FakePlatformPlayer(),
      loadTimeout: const Duration(milliseconds: 50),
    );
    final Future<String> error = player.loadErrors.first;
    await player.load('https://sofurryfiles.com/std/content/pkmn.mp3');
    expect(
      await error.timeout(const Duration(seconds: 5)),
      contains('Timed out'),
    );
    expect(player.failed, isTrue);
    expect(player.isInitialized, isTrue);
    await player.dispose();
  });
}

void player405() {
  test('§405 local/radio/streaming items build a Gallery detail post', () {
    const local = PlaylistItem(
      id: 7,
      title: 'Local song',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      artist: 'someone',
      filePath: '/music/song.opus',
      tags: ['pokemon'],
    );
    final post = playlistItemPost(local);
    expect(post.file, '/music/song.opus');
    expect(post.ext, 'opus');
    expect(post.tags['artist'], ['someone']);
    expect(
      post.tags['general'],
      containsAll(['pokemon', 'local_file', 'music']),
    );
    expect(post.uploaderName, 'someone');

    const radio = PlaylistItem(
      id: 8,
      title: 'Bronies radio',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.radio,
      url: 'https://stream.example.com/live',
    );
    final radioPost = playlistItemPost(radio);
    expect(radioPost.file, 'https://stream.example.com/live');
    expect(radioPost.ext, 'mp3');
    expect(radioPost.tags['general'], contains('radio'));

    const streaming = PlaylistItem(
      id: 9,
      title: 'Live video',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      url: 'https://stream.example.com/watch',
    );
    final streamPost = playlistItemPost(streaming);
    expect(streamPost.ext, 'mp4');
    expect(streamPost.tags['general'], containsAll(['streaming', 'video']));
  });
}

void creator407() {
  test('§407 Creator video thumbnail is never the video file', () {
    expect(manualThumbnailIsMediaFile('https://x.example/v.mp4'), isTrue);
    expect(manualThumbnailIsMediaFile('https://x.example/s.mp3'), isTrue);
    expect(manualThumbnailIsMediaFile('https://x.example/t.jpg'), isFalse);
    expect(manualThumbnailIsMediaFile(null), isFalse);
  });
}
