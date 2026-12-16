import 'package:e1547/shared/data/share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§495 direct media file urls are exportable as files', () {
    expect(Share.isDirectMediaFileUrl('https://x.test/song.mp3'), isTrue);
    expect(
      Share.isDirectMediaFileUrl('https://x.test/v.webm?token=abc'),
      isTrue,
    );
    expect(Share.isDirectMediaFileUrl('https://x.test/episode.opus'), isTrue);
    // Pages and live stream playlists are not files.
    expect(Share.isDirectMediaFileUrl('https://x.test/watch?v=1'), isFalse);
    expect(Share.isDirectMediaFileUrl('https://x.test/live.m3u8'), isFalse);
    expect(Share.isDirectMediaFileUrl(''), isFalse);
  });

  test('§495 comic cover is not an extra final image page', () {
    expect(
      Share.dedupeConsecutiveImages(['a.jpg', 'a.jpg', 'b.jpg', 'b.jpg']),
      ['a.jpg', 'b.jpg'],
    );
    final String md = Share.markdown(
      title: 'Comic',
      imageUrls: const [
        'https://x.test/cover.jpg',
        'https://x.test/cover.jpg',
        'https://x.test/p2.jpg',
      ],
    );
    expect('cover.jpg'.allMatches(md).length, 1);
    expect(md, contains('p2.jpg'));
  });
}
