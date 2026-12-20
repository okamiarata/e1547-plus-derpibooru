import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§798 isolation contains 16:9, never crops landscape', () {
    final String? js = episodePlayerIsolationJs(
      'https://anikoto.cz/watch/serie/ep-1',
    );
    expect(js, isNotNull);
    expect(js, contains('width:min(100vw,177.78vh)'));
    expect(js, contains('height:min(100vh,56.25vw)'));
    expect(js, contains('aspect-ratio:16/9'));
    expect(js, contains('object-fit:contain'));
    expect(js, isNot(contains("'width:100%;height:100%;max-width:100%")));
  });
}
