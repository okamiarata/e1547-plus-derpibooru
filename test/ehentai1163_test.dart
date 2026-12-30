import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:e1547/post/data/ehentai.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.body);
  final String body;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? r,
    Future<void>? c,
  ) async {
    if (o.uri.host.contains('api.')) {
      return ResponseBody.fromString(
        '{"gmetadata":[{"gid":123,"token":"0123456789","title":"T","category":"Manga","thumb":"https://ehgt.org/c.jpg","uploader":"u","posted":1700000000,"filecount":2,"rating":"4.0","tags":["artist:someone"],"expunged":false}]}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(body, 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() => websiteDocumentReader = null);
  test('§1163 sad panda image page detected', () {
    expect(
      ehentaiIsSadPanda('<img src="https://exhentai.org/img/sadpanda.jpg">'),
      isTrue,
    );
    expect(ehentaiHtmlUsable('<img src="/sad_panda.png">'), isFalse);
  });
  test('§1163 200 empty listing takes seeded hidden leg', () async {
    Map<String, String>? seenSeed;
    websiteDocumentReader =
        ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async {
          seenSeed = seedCookies;
          return '<a href="/g/123/0123456789/">g</a>';
        };
    final dio = Dio()..httpClientAdapter = _Adapter('<html>login wall</html>');
    final page = await ehentaiListingPage(
      dio,
      'https://exhentai.org',
      ehentaiSearchQuery(''),
      page: 1,
      signedIn: true,
      seedCookies: const {'ipb_member_id': 'x'},
    );
    expect(page.galleries, hasLength(1));
    expect(seenSeed, contains('ipb_member_id'));
  });
  test('§1163 legit No hits search never takes hidden leg', () async {
    var called = false;
    websiteDocumentReader =
        ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async {
          called = true;
          return '';
        };
    final dio = Dio()..httpClientAdapter = _Adapter('No hits found');
    final page = await ehentaiListingPage(
      dio,
      'https://exhentai.org',
      ehentaiSearchQuery('zzzz'),
      page: 1,
    );
    expect(page.rawEmpty, isTrue);
    expect(called, isFalse);
  });
}
