import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1312 like HAR write shape: accept */*, gallery referer', () {
    // HAR Okami 2026-12-31 15:05 CST: POST
    // /api/v2/galleries/<id>/favorite → 200
    // {favorited: true, num_favorites}, empty body,
    // accept */*, Origin + /g/<id>/ Referer, no
    // X-Requested-With. Cookie/Authorization
    // stripped on export, so both still ride from
    // the saved jar (§1308).
    final options = nhentaiFavoriteOptions(
      'access_token=fixture; age_verified=1',
      galleryId: 711013,
    );
    final headers = options!.headers!;
    expect(headers['Accept'], '*/*');
    expect(headers['Origin'], 'https://nhentai.net');
    expect(headers['Referer'], 'https://nhentai.net/g/711013/');
    expect(headers.containsKey('X-Requested-With'), isFalse);
    expect(headers['Authorization'], 'Bearer fixture');
    expect(headers['Cookie'], contains('access_token=fixture'));
    final script = nhentaiFavoriteHiddenScript(
      galleryId: 711013,
      favorite: true,
    );
    expect(script, contains("const headers = { 'accept': '*/*' };"));
    expect(script, isNot(contains('x-requested-with')));
    expect(
      script,
      contains('/api/v2/galleries/711013/favorite'),
    );
    expect(script, contains('"POST"'));
    final un = nhentaiFavoriteHiddenScript(
      galleryId: 711013,
      favorite: false,
    );
    expect(un, contains('"DELETE"'));
  });
}
