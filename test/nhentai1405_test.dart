import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1405 hidden budget named to executor, caller covers it', () {
    expect(nhentaiHiddenExecutorTimeout.inSeconds, 60);
    expect(
      nhentaiHiddenRunnerTimeout.inSeconds,
      greaterThan(nhentaiHiddenExecutorTimeout.inSeconds),
    );
  });

  test('§1405 scripts last twin wins, no invented refresh', () {
    final String favorites = nhentaiFavoritesHiddenScript(page: 1);
    final String like = nhentaiFavoriteHiddenScript(
      galleryId: 1,
      favorite: true,
    );
    for (final String script in [favorites, like]) {
      expect(script, contains('parts[parts.length - 1]'));
      expect(script, contains('cookieParts[cookieParts.length - 1]'));
      expect(script, contains('i >= 10'));
      expect(script, isNot(contains('/auth/')));
    }
  });
}
