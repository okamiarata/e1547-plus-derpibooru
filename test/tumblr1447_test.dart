import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1447 fav:me routes to user/likes, OAuth offset', () {
    final route = tumblrApiRouteForTags('fav:me');
    expect(route?.path, 'user/likes');
    final api = tumblrOAuthApiRoute(route!, page: 2);
    expect(api?.path, 'user/likes');
    expect(api?.query['offset'], '20');
    expect(tumblrOAuthOffsetPaginated(route), isTrue);
  });

  test('§1447 favorites() has Tumblr branch, no e621 fallthrough', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    final int start = client.indexOf('Future<List<Post>> favorites({');
    final int end = client.indexOf("'/favorites.json'", start);
    final String favorites = client.substring(start, end);
    expect(favorites, contains('§1447'));
    expect(favorites, contains('if (_isTumblr)'));
    expect(favorites, contains("query: {'tags': 'fav:me'}"));
    // Guest honest error, Bookmarks, no local like.
    expect(favorites, contains('hasTumblrOAuth(identity.headers)'));
    expect(favorites, contains('usa Bookmarks'));
    // Branch sits before the generic route.
    expect(
      favorites.indexOf('if (_isTumblr)'),
      lessThan(favorites.length),
    );
  });
}
