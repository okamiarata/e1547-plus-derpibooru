import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§434 synthetic radio Copy URL is real radio URL, never FA view/-7', () {
    const PlaylistItem radio = PlaylistItem(
      id: 7,
      title: 'Bronies Radio',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.radio,
      url: 'https://example.com/bronies/stream.mp3',
    );
    final post = playlistItemPost(radio);
    expect(post.id, -7);
    expect(
      postPageUrl(post: post, host: 'furaffinity.net'),
      'https://example.com/bronies/stream.mp3',
    );
  });
}
