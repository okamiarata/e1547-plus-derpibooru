import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

const String _favCards = '''
<html><body>
<a href="https://batcave.biz/38792-midnight-spider-man-2026.html">
  <img data-src="/uploads/mini/300x450/e3/abc.webp"
       alt="Midnight Spider-Man (2026-)">
</a>
</body></html>
''';

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1214 enmienda detail toggle state reads favourited', () {
    expect(
      batCaveDetailFavorited(
        '<a onclick="doDelFavorites(38792)">Remove</a>',
      ),
      isTrue,
    );
    expect(
      batCaveDetailFavorited(
        '<a onclick="doAddFavorites(38792)">Add to favorites</a>',
      ),
      isFalse,
    );
    expect(batCaveDetailFavorited('<html></html>'), isFalse);
  });

  test('§1214 enmienda toggle script never clicks unknown state', () {
    final String script = batCaveToggleScript(favorite: true);
    expect(script, contains('unknown-state'));
    expect(script, contains('doadd'));
    expect(script, contains('dodel'));
  });

  test('§1214 enmienda fav:me follows nav, hearts filled', () async {
    String? seenUrl;
    Map<String, String>? seeded;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seenUrl = pageUrl;
          seeded = seedCookies;
          expect(script, contains('favorites'));
          return jsonEncode({'outcome': 'ok', 'html': _favCards});
        };
    final List<Post> posts = await batCaveSearch(
      Dio(),
      tags: 'fav:me',
      sessionHeaders: const {'cookie': 'dle_user_id=1; dle_password=x'},
    );
    expect(seenUrl, 'https://batcave.biz/');
    expect(seeded, isNotEmpty);
    expect(posts, hasLength(1));
    expect(posts.single.isFavorited, isTrue);
  });

  test('§1214 enmienda like confirms, no-toggle names HAR', () async {
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          expect(pageUrl, 'https://batcave.biz/38792-x.html');
          return jsonEncode({'outcome': 'ok', 'active': true});
        };
    await batCaveSetFavorite(38792, 'x', favorite: true);

    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async => jsonEncode({'outcome': 'no-toggle'});
    await expectLater(
      batCaveSetFavorite(38792, 'x', favorite: true),
      throwsA(
        isA<BatCaveException>().having(
          (e) => e.message,
          'message',
          contains('HAR'),
        ),
      ),
    );
  });
}
