import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §812 E-Hentai Home "No posts" Signed in (Okami
/// 2026-12-20, build §790) while the public guest listing
/// carries galleries: the saved session's front-page
/// filters answer an empty listing. A public listing that
/// fails or empties with a session saved retries once as
/// guest; the front page is never a legit empty answer.
void main() {
  setUpAll(initializeTestApp);

  Map<String, dynamic> metadata() => {
    'gid': 123456,
    'token': '0123456789',
    'title': 'A Gallery',
    'category': 'Doujinshi',
    'thumb': 'https://ehgt.org/thumb.jpg',
    'uploader': 'some_uploader',
    'posted': '1767225600',
    'filecount': '3',
    'rating': '4.50',
    'expunged': false,
    'tags': ['artist:some artist', 'language:english'],
  };

  test('front page "No hits" is a wall, search empty is legit', () async {
    final Dio dio = Dio(
      BaseOptions(
        headers: const {
          HttpHeaders.cookieHeader:
              'ipb_member_id=123; ipb_pass_hash=abc',
        },
      ),
    )..httpClientAdapter = _Adapter(metadata(), sessionEmpty: true);
    await expectLater(
      ehentaiListingPage(dio, 'https://e-hentai.org', ehentaiSearchQuery(''), page: 1),
      throwsA(isA<EhentaiException>()),
    );
    final page = await ehentaiListingPage(
      dio,
      'https://e-hentai.org',
      ehentaiSearchQuery('zzzznope'),
      page: 1,
    );
    expect(page.rawEmpty, isTrue);
    expect(page.galleries, isEmpty);
  });

  test('signed-in empty home retries guest and loads', () async {
    final _Adapter adapter = _Adapter(metadata(), sessionEmpty: true);
    final Identity identity = const Identity(
      id: 1,
      host: 'https://e-hentai.org',
      username: 'tester',
      headers: const {
        HttpHeaders.cookieHeader:
            'ipb_member_id=123; ipb_pass_hash=abc',
      },
    );
    final Dio dio = createDefaultDio(identity)
      ..httpClientAdapter = adapter;
    final PostClient client = PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: identity),
      traits: ValueNotifier(
        const Traits(
          id: 1,
          userId: null,
          denylist: [],
          homeTags: '',
          avatar: null,
          perPage: null,
        ),
      ),
      identity: identity,
    );
    final List<Post> posts = await client.page(
      page: 1,
      limit: 30,
      query: {'tags': ''},
    );
    expect(posts.single.id, 123456);
    // First listing carried the session, the retry did not,
    // and the internal guest marker never left the app.
    final List<RequestOptions> listings = adapter.requests
        .where((r) => r.uri.host == 'e-hentai.org')
        .toList();
    expect(listings, hasLength(2));
    expect(
      listings.first.headers[HttpHeaders.cookieHeader],
      contains('ipb_member_id'),
    );
    expect(listings.last.headers[HttpHeaders.cookieHeader], isNull);
    expect(
      adapter.requests.any(
        (r) => r.headers.containsKey(ehentaiGuestHeader),
      ),
      isFalse,
    );
  });
}

/// Session requests answer the empty front page; guest
/// requests answer one gallery listing. gdata always
/// enriches.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.galleryMetadata, {required this.sessionEmpty});

  final Map<String, dynamic> galleryMetadata;
  final bool sessionEmpty;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.uri.host == 'api.e-hentai.org') {
      return ResponseBody.fromString(
        jsonEncode({
          'gmetadata': [galleryMetadata],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    final bool hasSession =
        '${options.headers[HttpHeaders.cookieHeader] ?? ''}'
            .contains('ipb_member_id');
    if (sessionEmpty && hasSession) {
      return ResponseBody.fromString(
        '<p>No hits found</p>',
        200,
      );
    }
    if (options.uri.queryParameters['f_search'] != null) {
      return ResponseBody.fromString('<p>No hits found</p>', 200);
    }
    return ResponseBody.fromString(
      '<a href="https://e-hentai.org/g/123456/0123456789/">g</a>',
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}
