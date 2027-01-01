import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1312 HAR favorites read shape: accept */*, root referer', () {
    // HAR Okami 2026-12-31 15:04 CST: GET
    // /api/v2/favorites?page=1 → 200, accept */*,
    // referer root, no Origin/X-Requested-With.
    // Cookie/Authorization stripped on export, so
    // both still ride from the saved jar (§1308).
    final options = nhentaiFavoritesOptions(
      'access_token=aaa.bbb.ccc; age_verified=1',
    );
    final headers = options!.headers!;
    expect(headers['Accept'], '*/*');
    expect(headers['Referer'], 'https://nhentai.net/');
    expect(headers.containsKey('Origin'), isFalse);
    expect(headers.containsKey('X-Requested-With'), isFalse);
    expect(headers['Authorization'], 'Bearer aaa.bbb.ccc');
    expect(headers['Cookie'], contains('access_token=aaa.bbb.ccc'));
    final script = nhentaiFavoritesHiddenScript(page: 1);
    expect(script, contains("const headers = { 'accept': '*/*' };"));
    expect(script, isNot(contains("headers['x-requested-with']")));
  });

  test('§1312 HAR favorites response rows parse, hard block holds', () {
    // Exact HAR response shape: result rows with
    // id/media_id/english_title/thumbnail/
    // thumbnail_width/height/num_pages/
    // num_favorites/tag_ids/blacklisted/suggestion,
    // plus num_pages/per_page/total.
    final data = {
      'result': [
        {
          'id': 111,
          'media_id': '222',
          'english_title': 'Fixture One',
          'japanese_title': 'Fixture JP',
          'thumbnail': 'galleries/222/thumb.webp',
          'thumbnail_width': 250,
          'thumbnail_height': 350,
          'num_pages': 20,
          'num_favorites': 42,
          'tag_ids': [1, 2, 3],
          'blacklisted': false,
          'suggestion': null,
        },
        {
          'id': 333,
          'media_id': '444',
          'english_title': 'Blocked Fixture',
          'japanese_title': '',
          'thumbnail': 'galleries/444/thumb.webp',
          'thumbnail_width': 250,
          'thumbnail_height': 350,
          'num_pages': 10,
          'num_favorites': 1,
          'tag_ids': [19440],
          'blacklisted': false,
          'suggestion': null,
        },
      ],
      'num_pages': 1,
      'per_page': 25,
      'total': 2,
    };
    final posts = parseNhentaiList(data);
    expect(posts, hasLength(1));
    expect(posts.single.id, 111);
    expect(posts.single.favCount, 42);
    expect(
      posts.single.preview,
      'https://t.nhentai.net/galleries/222/thumb.webp',
    );
    expect(nhentaiListRawCount(data), 2);
  });
}
