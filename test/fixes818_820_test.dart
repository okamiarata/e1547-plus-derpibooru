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

/// §818 E-Hentai Home "No posts" on §817 while Hot
/// loaded; §819 Picarto check opaque with the session
/// visible; §820 Tumblr Hot still duplicated
/// (Okami 2026-12-20 15:23-15:24 CST).
void main() {
  setUpAll(initializeTestApp);

  test('§818 home retries guest even without ipb_pass_hash', () async {
    final _Adapter adapter = _Adapter();
    // Saved capture with the member cookie but no
    // ipb_pass_hash pair: hasEhentaiSession says false,
    // yet the filtered front page answers empty and
    // the guest retry must still run.
    const Identity identity = Identity(
      id: 1,
      host: 'https://e-hentai.org',
      username: 'tester',
      headers: {HttpHeaders.cookieHeader: 'ipb_member_id=123; igneous=abc'},
    );
    expect(hasEhentaiSession(identity.headers, identity.host), isFalse);
    final Dio dio = createDefaultDio(identity)..httpClientAdapter = adapter;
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
    final List<RequestOptions> listings = adapter.requests
        .where((r) => r.uri.host == 'e-hentai.org')
        .toList();
    expect(listings, hasLength(2));
    expect(listings.last.headers[HttpHeaders.cookieHeader], isNull);
  });

  test('§819 Picarto Spanish signed-in lights, guest never', () {
    bool ready(Map<String, String> cookies, String page) =>
        customHostCaptureSessionReady(
          cookies: cookies,
          pageHtml: page,
          pageUrl: 'https://picarto.tv/',
          host: 'picarto.tv',
          expectedUsername: 'okamiarata',
        );
    // Visible-text probe shape: Spanish labels, bell
    // href, own profile href, cookie banner text.
    expect(
      ready(
        const {'remember_web_abc': 'x', 'cookie_consent': 'yes'},
        'Ilustraciones destacadas Notificaciones '
        'https://picarto.tv/okamiarata/profile '
        'Configuración de cookies Aceptar todo',
      ),
      isTrue,
    );
    expect(
      ready(
        const {'remember_web_abc': 'guest'},
        'Explorar Iniciar sesión Registrarse '
        'https://picarto.tv/explore/stream',
      ),
      isFalse,
    );
    expect(ready(const {'cookie_consent': 'yes'}, 'Notificaciones'), isFalse);
  });

  test('§820 Tumblr modern + legacy renditions collapse', () {
    final List<Post> posts = tumblrPostsFromDashboardHtml(
      // Same image, three modern renditions: leading
      // hash and filename hash differ per size.
      '"https://64.media.tumblr.com/aaaa1111/8f787404f15d862f-b0/s100x200/1111aaaa.jpg" '
      '"https://49.media.tumblr.com/bbbb2222/8f787404f15d862f-b0/s540x810/2222bbbb.jpg" '
      '"https://64.media.tumblr.com/cccc3333/8f787404f15d862f-b0/s1280x1920/3333cccc.jpg" '
      // Photoset sibling stays its own card.
      '"https://64.media.tumblr.com/dddd4444/8f787404f15d862f-b1/s540x810/4444dddd.jpg" '
      // Legacy size suffixes on numbered CDN hosts.
      '"https://64.media.tumblr.com/eeee5555/tumblr_xyz_500.jpg" '
      '"https://49.media.tumblr.com/eeee5555/tumblr_xyz_1280.jpg" '
      '"https://64.media.tumblr.com/eeee5555/tumblr_xyz_75sq.jpg"',
    );
    expect(posts, hasLength(3));
    expect(posts.first.file, contains('/s1280x1920/'));
    expect(posts.last.file, contains('_1280'));
  });
}

/// Session requests answer the empty front page; guest
/// requests answer one gallery listing (see §812).
class _Adapter implements HttpClientAdapter {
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
          'gmetadata': [
            {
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
              'tags': ['artist:some artist'],
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    final bool hasSession = '${options.headers[HttpHeaders.cookieHeader] ?? ''}'
        .contains('ipb_member_id');
    if (hasSession) {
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
