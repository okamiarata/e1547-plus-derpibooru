import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

PostClient _client(Dio dio) {
  final Identity identity = Identity(
    id: 1,
    host: 'https://toonkotsu.com',
    username: '',
    headers: null,
  );
  return PostClient(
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
}

const String _shellHtml =
    '<html><head><title>Just a moment...</title></head>'
    '<body>challenge-platform</body></html>';

const String _latestHtml =
    '<html><script>18:["\\\$","\\\$L24",null,{"first":'
    '[{"manga":{"id":"wtaf9vhae","title":"The Magic Key",'
    '"cover":"abc.jpg","status":"ongoing","rating":null,'
    '"follows":71,"authors":[],"artists":[],'
    '"updatedAt":"2026-12-18T12:40:44Z","tagNames":["Romance"]},'
    '"chapters":[],"more":0}]}]</script></html>';

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websiteJsonFetcher = null;
  });

  // §838 (Okami 2026-12-21 08:45 CST, §837 build:
  // «Latest answered without titles»): a 200 shell/
  // challenge body without the flight payload is a
  // refusal, not an empty listing — it must fall
  // through to the document retry and then the
  // hidden WebView instead of painting the error.
  test('§838 shell 200 falls through to WebView Latest', () async {
    int reads = 0;
    websiteDocumentReader = ({required host, required url}) async {
      reads++;
      return reads == 1 ? _shellHtml : _latestHtml;
    };
    final _Fake fake = _Fake((_) => ResponseBody.fromString(_shellHtml, 200));
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<Post> posts = await _client(dio).page(page: 1, limit: 30);
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('The Magic Key'));
    // §846: /api/latest shell first, then the RSC
    // attempt + document retry, all shell.
    expect(fake.requests, hasLength(3));
    expect(reads, 2);
  });

  // §838: Latest answering 200 but parsing empty
  // (shape change) still rescues Home through the
  // §737 guest browse fallback before the error.
  test('§838 empty Latest falls back to api/browse', () async {
    websiteDocumentReader = ({required host, required url}) async => _shellHtml;
    final _Fake fake = _Fake((options) {
      if (options.path.contains('/api/browse')) {
        return ResponseBody.fromString(
          '{"items":[{"id":"wtaf9vhae","title":"The Magic Key",'
          '"cover":"abc.jpg","tagNames":["Romance"]}]}',
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      return ResponseBody.fromString(_shellHtml, 200);
    });
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<Post> posts = await _client(dio).page(page: 1, limit: 30);
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('The Magic Key'));
  });

  // §838: a rendered document whose flight scripts
  // were already consumed still carries its cards in
  // the DOM; Latest/browse parse those.
  test('§838 DOM cards parse without flight payload', () {
    const String dom =
        '<html><body>'
        '<a href="/manga/wtaf9vhae"><img alt="The Magic Key" '
        'src="https://img.toonkotsu.com/api/cover/wtaf9vhae/abc.jpg?s=512">'
        '<h3>The Magic Key</h3></a>'
        '<a href="/manga/wother123"><img alt="Other &amp; One" '
        'src="https://img.toonkotsu.com/api/cover/wother123/def.jpg">'
        '</a>'
        '<a href="/browse">Browse</a>'
        '</body></html>';
    final List<Post> posts = toonkotsuLatestPosts(dom);
    expect(posts, hasLength(2));
    expect(posts.first.description, contains('The Magic Key'));
    expect(posts.last.description, contains('Other & One'));
    expect(toonkotsuBrowsePosts(dom), hasLength(2));
    expect(toonkotsuRscPayloadPresent(_latestHtml, '"first":['), isTrue);
    expect(toonkotsuRscPayloadPresent(_shellHtml, '"first":['), isFalse);
  });

  // §839 (Okami 2026-12-21 08:46 CST: «Sigue igual
  // anipm», black stage on §837): AniPM's player is a
  // cross-site settlar iframe whose session needs
  // third-party cookies and autoplay without a
  // gesture; the embedded player WebView must accept
  // both (only the sign-in captures did), and the
  // isolation must restore what an early pass hid so
  // the late-mounting player is not trapped.
  test('§839 AniPM player WebView cookies/autoplay/isolation', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('setAcceptThirdPartyCookies(platform, true)'));
    expect(video, contains('setMediaPlaybackRequiresUserGesture(false)'));
    final String? isolate = episodePlayerIsolationJs(
      'https://anipm.pk/anime/beastars-1544-oqiqjl?ep=e1.token',
    );
    expect(isolate, isNotNull);
    // §882 supersedes isolation for AniPM: page kept,
    // settlar iframe granted autoplay + scrolled to.
    expect(isolate, contains('__fluffyAniPm'));
    expect(isolate, isNot(contains('data-fluffy-hidden')));
  });
}
