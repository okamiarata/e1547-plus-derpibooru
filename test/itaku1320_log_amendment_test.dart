import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1320 enmienda log (Okami 2026-12-31 18:10 CST,
/// PC build §1300–§1309): pages 1–4 ok,
/// maturity=SFW+Questionable+NSFW, seeded=1, nsfw=0;
/// hidden nsfw-failed-timeout seeded=2 storage=1 and
/// the desktop runner burned its internal 40 s.
void main() {
  test('caller cap exceeds the 40 s internal runner cap', () {
    expect(
      itakuNsfwHiddenTimeout,
      greaterThan(const Duration(seconds: 40)),
    );
  });

  test('home query still asks every maturity incl. NSFW', () {
    final ItakuSearchQuery query = itakuSearchQuery('');
    expect(query.maturityRatings, contains('NSFW'));
    final Map<String, Object?> params = itakuImagesQueryParams(
      query,
      pageSize: 30,
    );
    expect(params['maturity_rating'], contains('NSFW'));
  });
}
