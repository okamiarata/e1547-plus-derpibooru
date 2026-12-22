import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§882 AniPM keeps its page, player scrolled into view', () {
    final String? js = episodePlayerIsolationJs(
      'https://anipm.pk/anime/nia-liston/episode-1',
    );
    expect(js, isNotNull);
    expect(js, contains('settlar'));
    expect(js, contains('scrollIntoView'));
    expect(js, contains('autoplay; encrypted-media'));
    // No isolation hiding the site play surface.
    expect(js, isNot(contains('data-fluffy-hidden')));
    expect(js, isNot(contains('position:fixed')));
  });

  test('§882 other episode pages still isolate', () {
    final String? js = episodePlayerIsolationJs(
      'https://hentaihaven.xxx/watch/some-anime/',
    );
    expect(js, contains('data-fluffy-hidden'));
  });
}
