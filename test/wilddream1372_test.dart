// §1372 (Okami 2027-01-01 10:42 CST, Android build
// §1344–§1351): WildDream like leg=hidden
// failed-unsupported status=403 — hidden WebView not
// mounted for WildDream Gallery (class §1365, local
// mount-always uncompiled); caller also abandoned the
// queued leg at 25 s vs executor 40 s.
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString('blocked', 403);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1372 hidden leg names its budget and signed=', () async {
    final Dio dio = Dio()..httpClientAdapter = _Adapter();
    Duration? seenTimeout;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          timeout,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seenTimeout = timeout;
          expect(script, contains('signed'));
          expect(script, contains('favbutton_'));
          return '{"status":200,"text":"1","signed":true}';
        };
    await wildDreamSetFavorite(
      dio,
      id: 42,
      favorite: true,
      cookie: 'session=fresh; theme=dark',
    );
    expect(seenTimeout, const Duration(seconds: 25));
    expect(
      wildDreamToggleHiddenSigned('{"status":403,"signed":true}'),
      isTrue,
    );
    expect(wildDreamToggleHiddenSigned('{"status":403}'), isFalse);
    expect(wildDreamToggleHiddenSigned('junk'), isFalse);
  });

  test('§1372 hidden WebView mounts for WildDream too (§1365)', () {
    final String host = File(
      'lib/post/widget/philomena_webview.dart',
    ).readAsStringSync();
    expect(host, contains('Offstage(child: PhilomenaWebView(host: host))'));
    expect(host, isNot(contains('final bool sourceHost')));
  });
}
