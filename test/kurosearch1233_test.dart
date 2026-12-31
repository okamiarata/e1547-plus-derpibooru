import 'package:e1547/files/data/cache.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/posts.dart';

/// §1233 (Okami 2026-12-30 16:13 CST): Kurosearch
/// sesión confirmada, grid warnings. Media keeps the
/// kurosearch Referer but drops the browser UA §1148
/// added over the app TLS stack (bot shape, §694/
/// §1153), and grid tiles paint the thumbnail tier.
void main() {
  test('rule34 media: Referer only, no browser UA, no cookie', () {
    for (final String url in [
      'https://wimg.rule34.xxx/thumbnails/1/thumbnail_a.jpg',
      'https://us.rule34.xxx/images/1/a.jpg',
      'https://api-cdn.rule34.xxx/samples/1/sample_a.jpg',
      'https://rule34.xxx/thumbnails/1/thumbnail_a.jpg',
    ]) {
      final Map<String, String>? headers = mediaHttpHeaders(url);
      expect(headers?['Referer'], 'https://kurosearch.com/', reason: url);
      expect(headers?.containsKey('User-Agent'), isFalse, reason: url);
      expect(headers?.containsKey('Cookie'), isFalse, reason: url);
    }
    expect(mediaHttpHeaders('https://notrule34.xxx/a.jpg'), isNull);
    expect(mediaHttpHeaders('https://example.com/a.jpg'), isNull);
  });

  test('kurosearch grid tile paints thumbnail, detail keeps sample', () {
    final Post post = samplePost(
      file: 'https://us.rule34.xxx/images/1/a.jpg',
      sample: 'https://api-cdn.rule34.xxx/samples/1/sample_a.jpg',
      preview: 'https://wimg.rule34.xxx/thumbnails/1/thumbnail_a.jpg',
    );
    expect(postTileImageSize(post), PostImageSize.preview);
    expect(
      postImageDisplayUrl(post, PostImageSize.sample),
      'https://api-cdn.rule34.xxx/samples/1/sample_a.jpg',
    );
    final Post other = samplePost(
      file: 'https://x/full.jpg',
      sample: 'https://x/sample.jpg',
      preview: 'https://x/preview.jpg',
    );
    expect(postTileImageSize(other), PostImageSize.sample);
  });

  test('solo host rule34 deja línea de fallo media', () {
    expect(kurosearchMediaLogHost('wimg.rule34.xxx'), isTrue);
    expect(kurosearchMediaLogHost('API-CDN.RULE34.XXX'), isTrue);
    expect(kurosearchMediaLogHost('notrule34.xxx'), isFalse);
    expect(kurosearchMediaLogHost('kurosearch.com'), isFalse);
  });
}
