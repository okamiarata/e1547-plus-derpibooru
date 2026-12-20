import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/toonkotsu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §716 HAR /api/tags shape: genre/theme/content/format.
  const Map<String, dynamic> tags = {
    'tags': [
      {'id': 'action', 'name': 'Action', 'group': 'genre'},
      {'id': 'martial-arts', 'name': 'Martial Arts', 'group': 'genre'},
      {'id': 'academy', 'name': 'Academy', 'group': 'theme'},
      {
        'id': 'adventurers-guilds',
        'name': 'Adventurers & Guilds',
        'group': 'theme',
      },
      {'id': 'webtoon', 'name': 'Webtoon', 'group': 'format'},
      {'id': 'gore', 'name': 'Gore', 'group': 'content'},
      {'id': 'action', 'name': 'Action', 'group': 'genre'},
    ],
  };

  test('§716 categories keep Genres/Themes only, in order', () {
    final List<ToonkotsuCategory> categories = parseToonkotsuCategories(tags);
    expect(categories.map((c) => c.name), [
      'Action',
      'Martial Arts',
      'Academy',
      'Adventurers & Guilds',
      'Webtoon',
    ]);
    expect(
      categories.where((c) => c.group == ToonkotsuCategoryGroup.genre),
      hasLength(2),
    );
    expect(categories.first.query, 'genre:Action');
    expect(categories[1].query, 'genre:Martial_Arts');
    expect(categories[3].query, 'theme:Adventurers_&_Guilds');
    expect(ToonkotsuCategoryGroup.genre.label, 'Genres');
    expect(ToonkotsuCategoryGroup.theme.label, 'Themes');
    expect(ToonkotsuCategoryGroup.format.label, 'Formats');
    expect(categories.last.query, 'format:Webtoon');
    expect(parseToonkotsuCategories('not json'), isEmpty);
  });

  test('§716 category query parses to browse tag names', () {
    final ToonkotsuQuery genre = toonkotsuParseQuery('genre:Martial_Arts');
    expect(genre.tagNames, ['Martial Arts']);
    expect(genre.text, isEmpty);
    final ToonkotsuQuery theme = toonkotsuParseQuery(
      'theme:Adventurers_&_Guilds',
    );
    expect(theme.tagNames, ['Adventurers & Guilds']);
  });

  // §716 HAR /browse?tags=Action RSC result items.
  const String browse = r'''
3:["$","div",null,{"filters":{"tags":["Action"]},"result":{"items":[{"id":"wwzq61b2n","title":"Blue Lock","cover":"abc.jpg","status":"ongoing","rating":7.84,"authors":["Muneyuki Kaneshiro"],"tagNames":["Action","Drama","Sports"]},{"id":"wwzq61b2n","title":"Dup","cover":"abc.jpg","tagNames":["Action"]},{"id":"wadult123","title":"Adult One","cover":"def.jpg","adult":true,"tagNames":["Action"]}],"total":3}}]
''';

  test('§716 browse payload parses only that category manga', () {
    final List<Post> posts = toonkotsuBrowsePosts(browse);
    expect(posts, hasLength(2));
    expect(posts.first.description.split('\n').first, 'Blue Lock');
    expect(posts.first.allTags, contains('action'));
    expect(posts.last.rating, Rating.e);
    expect(
      toonkotsuPostMatches(toonkotsuParseQuery('genre:Action'), posts.first),
      isTrue,
    );
    expect(
      toonkotsuPostMatches(toonkotsuParseQuery('genre:Romance'), posts.first),
      isFalse,
    );
    expect(toonkotsuBrowsePosts('<html>wall</html>'), isEmpty);
  });
}
