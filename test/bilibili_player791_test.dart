import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§791 Bilibili watch/player pages are embeds, not native media', () {
    expect(
      isEmbedPlayerUrl('https://www.bilibili.com/video/BV1xx411c7mD'),
      isTrue,
    );
    expect(
      isEmbedPlayerUrl(
        'https://player.bilibili.com/player.html?bvid=BV1xx411c7mD',
      ),
      isTrue,
    );
    expect(isEmbedPlayerUrl('https://www.bilibili.com/'), isFalse);
    expect(isEmbedPlayerUrl('https://upos.example.com/video.mp4'), isFalse);
  });

  test('§791 watch page resolves to official player, part kept', () {
    final String url = embeddedPlayerUrlFor(
      'https://www.bilibili.com/video/BV1xx411c7mD?p=3',
    );
    expect(url, contains('player.bilibili.com/player.html'));
    expect(url, contains('bvid=BV1xx411c7mD'));
    expect(url, contains('page=3'));
    expect(
      embeddedPlayerUrlFor('https://www.bilibili.com/video/av12345'),
      contains('aid=12345'),
    );
    expect(
      streamingResolvedUrl('https://www.bilibili.com/video/BV1xx411c7mD?p=2'),
      contains('page=2'),
    );
  });

  test('§791 external open goes back to the watch page', () {
    expect(
      canonicalExternalVideoUrl(
        'https://player.bilibili.com/player.html?bvid=BV1xx411c7mD&page=1',
      ),
      'https://www.bilibili.com/video/BV1xx411c7mD',
    );
  });
}
