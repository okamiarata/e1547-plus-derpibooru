import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1004 genres verbatim from Okami capture, none prohibited', () {
    expect(comixGenres, hasLength(31));
    expect(comixGenres.first, 'Action');
    expect(comixGenres.last, 'Wuxia');
    expect(comixGenres, containsAll(['Boys Love', 'Sci-Fi', 'Slice of Life']));
    for (final String genre in comixGenres) {
      expect(isProhibitedTag(genre), isFalse, reason: genre);
    }
  });

  test('§1004 genre query round-trips and browse fallback is real', () {
    expect(comixGenreQuery('Boys Love'), 'genre:boys_love');
    expect(comixGenreFromQuery('genre:sci_fi'), 'Sci-Fi');
    expect(comixGenreFromQuery('genre:unknown'), isNull);
    expect(
      comixListUrl('genre:action', 2),
      'https://comix.ws/browse?genres_in=6&content_rating='
      'safe,suggestive,erotica,pornographic&page=2',
    );
  });

  test('§1004 hidden script ticks the site checkbox by label', () {
    final String script = comixGenreScript('Slice of Life');
    expect(script, contains('Slice of Life'));
    expect(script, contains('input[type=checkbox]'));
    expect(script, contains('.click()'));
    expect(script, contains('/title/'));
  });
}
