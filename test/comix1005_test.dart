import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1005 explicit genres_in id uses the real browse route', () {
    // Okami pasted browse?genres_in=98953 without naming
    // the genre: the id is used as given, never assigned
    // to a genre by guess.
    expect(comixGenreIdFromQuery('genres_in:98953'), 98953);
    expect(
      comixListUrl('genres_in:98953', 1),
      'https://comix.ws/browse?genres_in=98953&content_rating='
      'safe,suggestive,erotica,pornographic',
    );
    expect(
      comixListUrl('genres_in:98953', 2),
      'https://comix.ws/browse?genres_in=98953&content_rating='
      'safe,suggestive,erotica,pornographic&page=2',
    );
  });

  test('§1005 ids discovered from site links/checkboxes/initial-data', () {
    final Map<String, int> found = parseComixGenreIds('''
      <a href="/browse?genres_in=111">Action</a>
      <label><input type="checkbox" value="222"> Romance</label>
      <script id="initial-data">{"genres":[{"id":333,"title":"Wuxia"}]}</script>
    ''');
    expect(found, {'Action': 111, 'Romance': 222, 'Wuxia': 333});
    expect(comixGenreId('Romance'), 222);
    expect(
      comixListUrl('genre:romance', 1),
      'https://comix.ws/browse?genres_in=222&content_rating='
      'safe,suggestive,erotica,pornographic',
    );
    // NSFW off: only safe,suggestive (Okami 11:22 CST).
    expect(
      comixListUrl('genres_in:98953', 1, nsfwHidden: true),
      'https://comix.ws/browse?genres_in=98953&content_rating='
      'safe,suggestive',
    );
    expect(
      comixContentRating(nsfwHidden: false),
      'safe,suggestive,erotica,pornographic',
    );
    // §1010 HAR verified every genre id (Mecha=18), so
    // no genre keeps the §1004 keyword fallback.
    expect(
      comixListUrl('genre:mecha', 1),
      'https://comix.ws/browse?genres_in=18&content_rating='
      'safe,suggestive,erotica,pornographic',
    );
  });

  test('§1005 genre script harvests ids and posts cards map', () {
    final String script = comixGenreScript('Action');
    expect(script, contains('genres_in'));
    expect(script, contains('genreIds'));
    final List<Post> posts = parseComixDomCards({
      'cards': [
        {
          'href': 'https://comix.ws/title/abc123-some-title',
          'cover': 'https://cdn.example/covers/abc.jpg',
          'title': 'Some Title',
        },
      ],
      'genreIds': {'Drama': '444'},
    });
    expect(posts, hasLength(1));
    expect(comixGenreId('Drama'), 444);
  });
}
