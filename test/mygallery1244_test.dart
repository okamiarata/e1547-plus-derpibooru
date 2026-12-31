import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1244 favorites script fetches served link, never clicks', () {
    final String script = myGalleryFavoritesScript('z');
    expect(script, contains('fetch(link.href'));
    expect(script, isNot(contains('link.click')));
    expect(script, contains('/modify/'));
    expect(script, contains('/z/'));
  });

  test('§1244 MyMangaGallery fav:me hearts full seeded', () async {
    Map<String, String> seeded = const {};
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seeded = seedCookies;
          expect(pageUrl, 'https://mymangagallery.com/');
          return jsonEncode({
            'outcome': 'ok',
            'html':
                '<a href="/z/9"><img alt="Obra" '
                'src="https://cdn.example/images/Obra/thumbnail/1.jpg">'
                '</a><a href="/z/9">Obra</a>',
          });
        };
    final posts = await myGallerySearch(
      Dio(),
      'mymangagallery.com',
      tags: 'fav:me',
      sessionHeaders: {
        'cookie': 'session=abc',
        customHostWebStorageSessionHeader: jsonEncode({'token': 't'}),
      },
    );
    expect(posts, hasLength(1));
    expect(posts.single.isFavorited, isTrue);
    expect(seeded, contains('session'));
  });

  test('§1244 runner throw honest error, session kept', () async {
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async => throw StateError('bridge');
    await expectLater(
      myGallerySearch(Dio(), 'mymangagallery.com', tags: 'fav:me'),
      throwsA(
        isA<MyGalleryException>().having(
          (e) => e.message,
          'message',
          contains('no se borró'),
        ),
      ),
    );
  });
}
