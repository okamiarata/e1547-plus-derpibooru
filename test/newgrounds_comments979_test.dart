import 'package:dio/dio.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §979: opening a Newgrounds post asked the booru
/// `/comments.json?group_by=comment&search[post_id]=…`
/// route and 404ed (Okami 2026-12-24). Known non-booru
/// sources without their own comment route must never
/// fall through to e621-shaped comment routes; booru,
/// Philomena and DeviantArt keep theirs.
void main() {
  setUpAll(initializeTestApp);

  Dio stubDio(String baseUrl, List<String> requested) {
    final Dio dio = Dio(BaseOptions(baseUrl: baseUrl));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requested.add(options.uri.path);
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: options.uri.path.contains('search/comments')
                  ? {'comments': <Object>[]}
                  : <Object>[],
            ),
          );
        },
      ),
    );
    return dio;
  }

  CommentClient clientFor(String host, List<String> requested) => CommentClient(
    dio: stubDio(host, requested),
    identity: Identity(id: 1, host: host, username: null, headers: null),
  );

  test('Newgrounds and siblings throw without any request', () async {
    for (final String host in [
      'https://www.newgrounds.com',
      'https://pawchive.pw',
      'https://www.tumblr.com',
      'https://www.furaffinity.net',
      'https://mangadex.org',
      'https://hanime.tv',
    ]) {
      final List<String> requested = [];
      final CommentClient client = clientFor(host, requested);
      expect(hostHasInAppComments(host), isFalse, reason: host);
      await expectLater(
        () async => client.page(query: {'search[post_id]': '175676983'}),
        throwsUnsupportedError,
        reason: host,
      );
      await expectLater(
        () async => client.create(postId: 1, content: 'hi'),
        throwsUnsupportedError,
        reason: host,
      );
      expect(requested, isEmpty, reason: host);
    }
  });

  test('booru, Philomena and DeviantArt keep their routes', () async {
    expect(hostHasInAppComments('https://e621.net'), isTrue);
    expect(hostHasInAppComments('https://my-booru.example'), isTrue);
    expect(hostHasInAppComments('https://derpibooru.org'), isTrue);
    expect(hostHasInAppComments('https://www.deviantart.com'), isTrue);

    final List<String> booruRequests = [];
    await clientFor('https://e621.net', booruRequests).page();
    expect(booruRequests, ['/comments.json']);

    final List<String> philomenaRequests = [];
    await clientFor(
      'https://derpibooru.org',
      philomenaRequests,
    ).page(query: {'search[post_id]': '1'});
    expect(philomenaRequests, ['/api/v1/json/search/comments']);
  });
}
