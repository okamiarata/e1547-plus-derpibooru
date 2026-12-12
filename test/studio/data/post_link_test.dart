import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared link→post helper ([resolvePublicationLink] and
/// [PublicationLinkResolver]) and the template image-URL paste
/// ([templateImageUrlForPaste]): every supported source resolves
/// to its post, unsupported links and failed fetches are reported
/// instead of breaking, and the resolver never re-fetches a link
/// it already resolved.
///
/// No live reads: every response comes from a fake Dio
/// (InterceptorsWrapper), except the FurAffinity submission page
/// and the FxTwitter status, which reuse the captured fixtures
/// from the adapter tests (`test/post/data/fixtures/fa/view.html`,
/// `test/post/data/fixtures/twitter/status-photo.json`).
void main() {
  /// A Philomena image JSON (inline — the parser is tolerant, so
  /// only the fields the tests assert on are needed).
  Map<String, dynamic> philomenaImage({
    required int id,
    Map<String, dynamic>? representations,
  }) => {
    'id': id,
    'width': 1200,
    'height': 900,
    'mime_type': 'image/png',
    'format': 'png',
    'tags': ['oc', 'safe'],
    'representations':
        representations ??
        {
          'full': 'https://derpicdn.net/img/view/2026/1/1/3942193__full.png',
          'medium':
              'https://derpicdn.net/img/view/2026/1/1/3942193__medium.png',
          'large': 'https://derpicdn.net/img/view/2026/1/1/3942193__large.png',
          'thumb': 'https://derpicdn.net/img/view/2026/1/1/3942193__thumb.png',
        },
    'source_urls': ['https://example.com/source'],
    'uploader': 'okamiarata',
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
    'score': 42,
    'faves': 10,
    'comment_count': 3,
    'description': 'A test image.',
  };

  /// An e621 post JSON (inline — every field the parser throws on
  /// must be present).
  Map<String, dynamic> e621Post({required int id}) => {
    'id': id,
    'files': {
      'original': {
        'url': 'https://static1.e621.net/data/xx/yy/file.png',
        'width': 1000,
        'height': 800,
      },
      'sample': {'jpg': 'https://static1.e621.net/data/sample/file.jpg'},
      'preview': {'jpg': 'https://static1.e621.net/data/preview/file.jpg'},
      'meta': {'has_sample': true, 'ext': 'png', 'size': 123456},
      'video': <String, dynamic>{},
    },
    'tags': {
      'general': ['oc', 'safe'],
      'species': <String>[],
      'character': <String>[],
      'copyright': <String>[],
      'artist': <String>[],
      'invalid': <String>[],
      'lore': <String>[],
      'meta': <String>[],
    },
    'uploader_id': 42,
    'uploader_name': 'okamiarata',
    'created_at': '2026-01-01T00:00:00.000-05:00',
    'updated_at': '2026-01-01T00:00:00.000-05:00',
    'stats': {
      'score': {'total': 5},
      'vote': 1,
      'fav_count': 3,
      'is_favorited': false,
      'comment_count': 2,
    },
    'flags': {'deleted': false},
    'rating': 's',
    'description': 'A test post.',
    'sources': ['https://example.com'],
    'pools': <int>[],
    'relationships': {'parent_id': null, 'children': <int>[]},
    'has': {'children': false, 'active_children': false},
  };

  Map<String, dynamic> loadTwitterJson(String name) =>
      jsonDecode(
            File('test/post/data/fixtures/twitter/$name').readAsStringSync(),
          )
          as Map<String, dynamic>;

  String loadFaHtml(String name) =>
      File('test/post/data/fixtures/fa/$name').readAsStringSync();

  /// A Dio that answers from [responses] (URL → (status, body))
  /// and counts requests. A status of 404 (or any 4xx/5xx) makes
  /// Dio throw, like a real fetch.
  ({Dio dio, int Function() requests, List<String> cookies}) fakeDio(
    Map<String, (int, Object?)> responses,
  ) {
    int count = 0;
    final List<String> cookies = <String>[];
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          count++;
          final Object? cookie = options.headers[HttpHeaders.cookieHeader];
          if (cookie != null) cookies.add(cookie.toString());
          final (int, Object?)? hit = responses[options.uri.toString()];
          if (hit == null) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: 404),
                type: DioExceptionType.badResponse,
              ),
            );
            return;
          }
          // Like a real Dio (validateStatus), an error status
          // rejects instead of resolving with an error body.
          if (hit.$1 >= 400) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: hit.$1,
                  data: hit.$2,
                ),
                type: DioExceptionType.badResponse,
              ),
            );
            return;
          }
          handler.resolve(
            Response(requestOptions: options, statusCode: hit.$1, data: hit.$2),
          );
        },
      ),
    );
    return (dio: dio, requests: () => count, cookies: cookies);
  }

  group('resolvePublicationLink', () {
    test('Philomena link resolves to the post (medium as sample)', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({
            'https://derpibooru.org/api/v1/json/images/3942193': (
              200,
              {'image': philomenaImage(id: 3942193)},
            ),
          });
      final PublicationLinkResolution result = await resolvePublicationLink(
        'https://derpibooru.org/images/3942193',
        dio: fake.dio,
      );
      expect(result, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          result as PublicationLinkResolved;
      expect(resolved.post.id, 3942193);
      expect(resolved.host, 'derpibooru.org');
      expect(resolved.kind, 'philomena');
      expect(
        resolved.post.sample,
        'https://derpicdn.net/img/view/2026/1/1/3942193__medium.png',
      );
      expect(fake.requests(), 1);
    });

    test('e621 link resolves to the post (sample jpg)', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({
            'https://e621.net/posts/1234567.json?v2=true&mode=extended': (
              200,
              e621Post(id: 1234567),
            ),
          });
      final PublicationLinkResolution result = await resolvePublicationLink(
        'https://e621.net/posts/1234567',
        dio: fake.dio,
      );
      expect(result, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          result as PublicationLinkResolved;
      expect(resolved.post.id, 1234567);
      expect(resolved.host, 'e621.net');
      expect(resolved.kind, 'e621');
      expect(
        resolved.post.sample,
        'https://static1.e621.net/data/sample/file.jpg',
      );
      expect(resolved.post.uploaderName, 'okamiarata');
    });

    test('FurAffinity link resolves via the submission page', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({
            'https://furaffinity.net/view/49338772': (
              200,
              loadFaHtml('view.html'),
            ),
          });
      final PublicationLinkResolution result = await resolvePublicationLink(
        'https://www.furaffinity.net/view/49338772/',
        dio: fake.dio,
        furAffinityCookie: 'a=1; b=2',
      );
      expect(result, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          result as PublicationLinkResolved;
      expect(resolved.post.id, 49338772);
      expect(resolved.post.uploaderName, 'annetpeas');
      expect(resolved.kind, 'furaffinity');
      // The stored session cookies go on the request.
      expect(fake.cookies, ['a=1; b=2']);
    });

    test('Twitter link resolves via the FxTwitter status', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({
            'https://api.fxtwitter.com/2/status/2128238571848884457': (
              200,
              loadTwitterJson('status-photo.json'),
            ),
          });
      final PublicationLinkResolution result = await resolvePublicationLink(
        'https://x.com/NASA/status/2128238571848884457',
        dio: fake.dio,
      );
      expect(result, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          result as PublicationLinkResolved;
      expect(resolved.post.id, int.parse('2128238571848884457'));
      expect(resolved.post.uploaderName, 'NASA');
      expect(resolved.kind, 'twitter');
      expect(resolved.post.sample, isNotNull);
    });

    test('DeviantArt deviation resolves via oEmbed to Gallery post', () async {
      // Phone 2026-12-11: Watch feed loaded but its card
      // opened the embedded browser — DeviantArt was missing
      // from the shared link parser/resolver.
      const String link =
          'https://www.deviantart.com/niphion/art/Adoptable-123456789';
      expect(parseCharacterPublicationLink(link), (
        host: 'deviantart.com',
        kind: 'deviantart',
        id: 123456789,
      ));
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({
            'https://backend.deviantart.com/oembed?url='
                'https%3A%2F%2Fwww.deviantart.com%2Fniphion%2Fart'
                '%2FAdoptable-123456789': (
              200,
              {
                'type': 'photo',
                'title': 'Adoptable',
                'url': 'https://images-wixmp.example/file.jpg',
                'width': 800,
                'height': 1000,
                'author_name': 'niphion',
                'safety': 'nonadult',
                'tags': 'adoptable, wolf',
              },
            ),
          });
      final PublicationLinkResolution result = await resolvePublicationLink(
        link,
        dio: fake.dio,
      );
      expect(result, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          result as PublicationLinkResolved;
      expect(resolved.host, 'deviantart.com');
      expect(resolved.kind, 'deviantart');
      expect(resolved.post.id, 123456789);
      expect(resolved.post.uploaderName, 'niphion');
    });

    test('a non-publication link is unsupported, with no request', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({});
      final PublicationLinkResolution result = await resolvePublicationLink(
        'https://example.com/a-board-or-doc',
        dio: fake.dio,
      );
      expect(result, isA<PublicationLinkUnsupported>());
      expect(fake.requests(), 0);
    });

    test('a 404 on a publication link fails with a readable message', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({'https://derpibooru.org/api/v1/json/images/1': (404, '')});
      final PublicationLinkResolution result = await resolvePublicationLink(
        'https://derpibooru.org/images/1',
        dio: fake.dio,
      );
      expect(result, isA<PublicationLinkFailed>());
      expect((result as PublicationLinkFailed).message, contains('404'));
    });
  });

  group('publicationPostCoverUrl', () {
    test('prefers the sample over the preview and the file', () {
      final Post post = PhilomenaPost.fromJson(philomenaImage(id: 3942193));
      expect(
        publicationPostCoverUrl(post),
        'https://derpicdn.net/img/view/2026/1/1/3942193__medium.png',
      );
    });

    test('falls back to the preview, then the file', () {
      final Post post = PhilomenaPost.fromJson(
        philomenaImage(
          id: 3942193,
          representations: {
            'full': 'https://derpicdn.net/img/view/2026/1/1/3942193__full.png',
            'thumb':
                'https://derpicdn.net/img/view/2026/1/1/3942193__thumb.png',
          },
        ),
      );
      expect(
        publicationPostCoverUrl(post),
        'https://derpicdn.net/img/view/2026/1/1/3942193__thumb.png',
      );
    });

    test('is null when the post has no image', () {
      final Post post = PhilomenaPost.fromJson({'id': 1});
      expect(publicationPostCoverUrl(post), isNull);
    });
  });

  group('PublicationLinkResolver cache', () {
    test('resolves a link once, then reuses the cached Future', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({
            'https://derpibooru.org/api/v1/json/images/3942193': (
              200,
              {'image': philomenaImage(id: 3942193)},
            ),
          });
      final PublicationLinkResolver resolver = PublicationLinkResolver(
        createDio: () => fake.dio,
      );
      const String link = 'https://derpibooru.org/images/3942193';
      final PublicationLinkResolution first = await resolver.resolve(link);
      final PublicationLinkResolution second = await resolver.resolve(link);
      expect(first, isA<PublicationLinkResolved>());
      expect(second, same(first));
      expect(fake.requests(), 1);
      resolver.invalidate(link);
      await resolver.resolve(link);
      expect(fake.requests(), 2);
    });
  });

  group('isDirectImageUrl', () {
    test('image extensions, any case, with query strings', () {
      expect(isDirectImageUrl('https://example.com/a.png'), isTrue);
      expect(isDirectImageUrl('https://example.com/a.JPG?x=1'), isTrue);
      expect(isDirectImageUrl('https://example.com/a.webp'), isTrue);
      expect(isDirectImageUrl('https://example.com/a.jpeg'), isTrue);
      expect(isDirectImageUrl('https://example.com/a.gif'), isTrue);
      expect(isDirectImageUrl('https://example.com/a.bmp'), isTrue);
    });

    test('post links, pages and non-http URLs are not direct images', () {
      expect(
        isDirectImageUrl('https://derpibooru.org/images/3942193'),
        isFalse,
      );
      expect(isDirectImageUrl('https://example.com/a-page'), isFalse);
      expect(isDirectImageUrl('https://example.com/a.png/page'), isFalse);
      expect(isDirectImageUrl('ftp://example.com/a.png'), isFalse);
      expect(isDirectImageUrl('not a url'), isFalse);
    });
  });

  group('templateImageUrlForPaste', () {
    test('a direct image URL is stored as-is, with no request', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({});
      expect(
        await templateImageUrlForPaste(
          'https://example.com/owo.png',
          dio: fake.dio,
        ),
        'https://example.com/owo.png',
      );
      expect(fake.requests(), 0);
    });

    test('a post link resolves to the post sample (mosaic cover)', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({
            'https://derpibooru.org/api/v1/json/images/3942193': (
              200,
              {'image': philomenaImage(id: 3942193)},
            ),
          });
      expect(
        await templateImageUrlForPaste(
          'https://derpibooru.org/images/3942193',
          dio: fake.dio,
        ),
        'https://derpicdn.net/img/view/2026/1/1/3942193__medium.png',
      );
    });

    test('an unsupported link throws a dialog-ready error', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({});
      await expectLater(
        templateImageUrlForPaste(
          'https://example.com/a-board-or-doc',
          dio: fake.dio,
        ),
        throwsA(
          isA<TemplateImageUrlException>().having(
            (e) => e.message,
            'message',
            contains('not an image link'),
          ),
        ),
      );
      expect(fake.requests(), 0);
    });

    test('a failed fetch throws the resolution message', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({'https://derpibooru.org/api/v1/json/images/1': (404, '')});
      await expectLater(
        templateImageUrlForPaste(
          'https://derpibooru.org/images/1',
          dio: fake.dio,
        ),
        throwsA(
          isA<TemplateImageUrlException>().having(
            (e) => e.message,
            'message',
            contains('404'),
          ),
        ),
      );
    });

    test('a post with no image throws instead of storing nothing', () async {
      final ({Dio dio, int Function() requests, List<String> cookies}) fake =
          fakeDio({
            'https://derpibooru.org/api/v1/json/images/1': (
              200,
              {'image': philomenaImage(id: 1, representations: {})},
            ),
          });
      await expectLater(
        templateImageUrlForPaste(
          'https://derpibooru.org/images/1',
          dio: fake.dio,
        ),
        throwsA(
          isA<TemplateImageUrlException>().having(
            (e) => e.message,
            'message',
            contains('no image'),
          ),
        ),
      );
    });
  });
}
