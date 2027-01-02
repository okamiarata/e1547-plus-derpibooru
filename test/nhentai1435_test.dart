import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1435 hidden legs boot /api/v2/config before poll', () {
    final favorites = nhentaiFavoritesHiddenScript(page: 1);
    final like = nhentaiFavoriteHiddenScript(galleryId: 1, favorite: true);
    for (final script in [favorites, like]) {
      expect(script, contains('/api/v2/config'));
      expect(script, contains('config: configStatus'));
      // Signed alone no longer cuts the rotation poll short.
      expect(script, isNot(contains('signed && i >= 10')));
      expect(script, contains('i < 16'));
    }
  });

  test('§1435 config warm runs before the retry fetch', () {
    final script = nhentaiFavoriteHiddenScript(galleryId: 1, favorite: true);
    // The favourite URL is defined before the warm call; what
    // matters is config runs before the post-poll retry fetch.
    expect(
      script.indexOf('/api/v2/config'),
      lessThan(script.indexOf('res = await fetch(url', script.indexOf('i < 16'))),
    );
  });
}
