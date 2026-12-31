import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1239 DLE toggle state reads favourited', () {
    expect(
      batCaveDetailFavorited(
        "<img onclick=\"doFavorites('38792', 'minus', 0); return false;\" title=\"Remove\">",
      ),
      isTrue,
    );
    expect(
      batCaveDetailFavorited(
        '<a href="index.php?do=favorites&doaction=del&id=38792">x</a>',
      ),
      isTrue,
    );
    expect(
      batCaveDetailFavorited(
        "<img onclick=\"doFavorites('38792', 'plus', 0); return false;\">",
      ),
      isFalse,
    );
  });
  test('§1239 toggle script DLE shape, own id, known wins', () {
    final s = batCaveToggleScript(favorite: true, newsId: 38792);
    expect(s, contains('dofavorites'));
    expect(s, contains('plus|minus'));
    expect(s, contains('wantId = 38792'));
    expect(s, contains('known || unknown'));
    expect(s, contains('img,[onclick]'));
  });
  test('§1239 favorites script DLE nav, toggles excluded', () {
    final s = batCaveFavoritesScript();
    expect(s, contains(r'do=(favorites?'));
    expect(s, contains('doaction=(add|del)'));
  });
}
