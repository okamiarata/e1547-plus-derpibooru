import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/toonkotsu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §715 HAR toonkotsu-latest payload shape.
  const String payload = r'''
18:["$","$L24",null,{"first":[{"manga":{"id":"wtaf9vhae","title":"The Magic Key","cover":"abc.jpg","status":"ongoing","rating":null,"follows":71,"authors":[],"artists":[],"updatedAt":"2026-12-18T12:40:44Z","addedAt":"2026-11-07T19:45:58Z","tagNames":["Romance"]},"chapters":[{"id":"wtaf9vhae~x~mbubvnegugg4~ch0014","volume":null,"number":"14","title":null,"pages":2,"date":"2026-12-18T12:40:44Z","groups":["No group"]}],"more":0},{"manga":{"id":"wadult123","title":"Adult One","cover":"def.jpg","adult":true,"authors":["A"],"updatedAt":"2026-12-18T11:00:00Z","tagNames":[]},"chapters":[{"id":"wadult123~x~tok~ch0002","number":"2","date":"2026-12-18T11:00:00Z","groups":["Grp"]}],"more":1},{"manga":{"id":"wtaf9vhae","title":"Dup","cover":"abc.jpg"},"chapters":[],"more":0}]}]
''';

  test('§715 Latest parses titles newest chapter first', () {
    final List<Post> posts = toonkotsuLatestPosts(payload);
    expect(posts, hasLength(2));
    expect(posts.first.description.split('\n').first, 'The Magic Key');
    expect(posts.first.description, contains('Latest: Chapter 14 · No group'));
    expect(
      posts.first.preview,
      'https://img.toonkotsu.com/api/cover/wtaf9vhae/abc.jpg?s=512',
    );
    expect(posts.first.updatedAt, DateTime.utc(2026, 12, 18, 12, 40, 44));
    expect(posts.first.pools, [toonkotsuPoolId('wtaf9vhae')]);
    expect(posts.last.rating, Rating.e);
  });

  test('§715 Latest escaped flight + empty payload', () {
    final String escaped = payload.replaceAll('"', r'\"');
    expect(toonkotsuLatestPosts(escaped), hasLength(2));
    expect(toonkotsuLatestPosts('<html>no data</html>'), isEmpty);
  });

  test('§715 Hot order:rank is not plain Home', () {
    expect(toonkotsuParseQuery('order:rank').orderScore, isTrue);
    expect(toonkotsuParseQuery('').orderScore, isFalse);
    expect(toonkotsuParseQuery('').searchText, isEmpty);
  });
}
