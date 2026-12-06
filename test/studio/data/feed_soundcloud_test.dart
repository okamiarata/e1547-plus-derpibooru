import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// SoundCloud resolver tests (Part A): the profile page
/// carries the numeric user ID, and the native feed URL is
/// built from it. The Dio is stubbed — no network.
void main() {
  Dio stubDio({String? body, int statusCode = 200, DioException? error}) {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (error != null) {
            handler.reject(error);
          } else {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                data: body ?? '',
                statusCode: statusCode,
              ),
            );
          }
        },
      ),
    );
    return dio;
  }

  group('soundCloudUserIdFromPage', () {
    test('prefers the soundcloud:users URN', () {
      expect(
        soundCloudUserIdFromPage(
          '<html><body><a href="soundcloud:users:1525250">x</a></body></html>',
        ),
        '1525250',
      );
    });

    test('falls back to the numeric ID in an api URL', () {
      expect(
        soundCloudUserIdFromPage(
          '{"url":"https://api.soundcloud.com/users/1525250/tracks"}',
        ),
        '1525250',
      );
    });

    test('the URN wins over the api URL', () {
      expect(
        soundCloudUserIdFromPage(
          'soundcloud:users:111 https://api.soundcloud.com/users/222',
        ),
        '111',
      );
    });

    test('a page with no user ID gives null', () {
      expect(soundCloudUserIdFromPage('<html></html>'), isNull);
    });
  });

  group('FeedClient.resolveSoundCloudFeed', () {
    const String feedUrl =
        'https://feeds.soundcloud.com/users/soundcloud:users:1525250/sounds.rss';

    test('a username resolves through the profile page', () async {
      final FeedClient client = FeedClient(
        dio: stubDio(body: '<html>soundcloud:users:1525250</html>'),
      );
      expect(await client.resolveSoundCloudFeed('eelkekleijn'), feedUrl);
    });

    test('a profile URL resolves the same way', () async {
      final FeedClient client = FeedClient(
        dio: stubDio(
          body: '{"url":"https://api.soundcloud.com/users/1525250"}',
        ),
      );
      expect(
        await client.resolveSoundCloudFeed(
          'https://soundcloud.com/eelkekleijn',
        ),
        feedUrl,
      );
    });

    test('a page with no user ID gives null', () async {
      final FeedClient client = FeedClient(dio: stubDio(body: '<html></html>'));
      expect(await client.resolveSoundCloudFeed('nobody'), isNull);
    });

    test('a 404 profile page gives null', () async {
      final FeedClient client = FeedClient(dio: stubDio(statusCode: 404));
      expect(await client.resolveSoundCloudFeed('nobody'), isNull);
    });

    test('a network failure gives null, never throws', () async {
      final FeedClient client = FeedClient(
        dio: stubDio(
          error: DioException(
            requestOptions: RequestOptions(path: 'https://example.com/'),
            type: DioExceptionType.connectionError,
          ),
        ),
      );
      expect(await client.resolveSoundCloudFeed('eelkekleijn'), isNull);
    });

    test('an empty username gives null without fetching', () async {
      final FeedClient client = FeedClient(
        dio: stubDio(
          error: DioException(
            requestOptions: RequestOptions(path: 'https://example.com/'),
          ),
        ),
      );
      expect(await client.resolveSoundCloudFeed('   '), isNull);
    });
  });
}
