import 'package:e1547/post/data/comix.dart';
import 'package:e1547/post/widget/detail/widget/likes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1213 Comix heart shown, library toggle script', () {
    expect(supportsPostFavorite('https://comix.ws'), isTrue);
    final String script = comixToggleScript(favorite: true);
    expect(script, contains('bookmark|library|follow'));
    expect(script, contains('no-toggle'));
    expect(comixToggleScript(favorite: false), contains('var want = false'));
  });

  test('§1213 library script follows site nav, names login', () {
    final String script = comixLibraryScript();
    expect(script, contains('library|bookmarks'));
    expect(script, contains('no-link'));
    expect(script, contains('login'));
  });
}
