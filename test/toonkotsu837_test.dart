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

PostClient _client(Dio dio, {Map<String, String>? headers}) {
  final Identity identity = Identity(
    id: 1,
    host: 'https://toonkotsu.com',
    username: '',
    headers: headers,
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

  // §837 (Okami 2026-12-20 22:36 CST: «Toonkotsu aun no
  // funciona», log /latest 403 twice, Home skeleton):
  // the hidden-WebView read script starts on the
  // Cloudflare challenge page and dies when the solved
  // challenge reloads the page under it, so the first
  // read returns the interstitial. A second read rides
  // the now-live clearance and must be tried before
  // giving up.
  test('§837 ToonKotsu WebView read retries past challenge', () async {
    int reads = 0;
    websiteDocumentReader = ({required host, required url}) async {
      reads++;
      if (reads == 1) {
        return '<html><head><title>Just a moment...</title></head>'
            '<body>challenge-platform</body></html>';
      }
      return _latestHtml;
    };
    final _Fake fake = _Fake((_) => ResponseBody.fromString('blocked', 403));
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<Post> posts = await _client(dio).page(page: 1, limit: 30);
    expect(reads, 2);
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('The Magic Key'));
  });

  // §837: with a saved session the §737 retry dropped
  // the cookie but added no Referer and kept the RSC
  // request shape the bot check refuses; the retry is
  // the browser document shape (Referer + text/html,
  // no RSC headers), cookie dropped.
  test('§837 ToonKotsu retry is document-shaped with Referer', () async {
    int latestCalls = 0;
    final _Fake fake = _Fake((options) {
      // §846: /api/latest is Home's primary route and
      // refuses here too; the RSC document is the
      // fallback whose retry shape §837 pins.
      if (options.path.contains('/api/latest')) {
        return ResponseBody.fromString('blocked', 403);
      }
      latestCalls++;
      return latestCalls == 1
          ? ResponseBody.fromString('blocked', 403)
          : ResponseBody.fromString(_latestHtml, 200);
    });
    final Dio dio = Dio()..httpClientAdapter = fake;
    final List<Post> posts = await _client(
      dio,
      headers: const {'Cookie': 'session=stale'},
    ).page(page: 1, limit: 30);
    expect(posts, hasLength(1));
    // api/latest attempt + guest retry, then the RSC
    // attempt + document retry.
    expect(fake.requests, hasLength(4));
    final RequestOptions retry = fake.requests.last;
    expect(retry.headers['Referer'], 'https://toonkotsu.com/');
    expect(retry.headers['Accept'], contains('text/html'));
    expect(retry.headers.containsKey('RSC'), isFalse);
    expect(retry.headers.containsKey('Cookie'), isFalse);
  });
}
