import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1276 (Okami 2026-12-31 09:51 CST, PC build
/// §1266–§1275): «itaku si muestra newest en home pero
/// no nsfw». Newest (§1271) landed, token seeding
/// (§1272) in, still no NSFW: a saved token can be
/// expired or the wrong stored entry, so Dio reads
/// guest and the site caps maturity. Zero e-rated
/// rows with NSFW asked + session saved retries in
/// the hidden seeded website session (§1191 leg).
void main() {
  test('hidden images URL repeats maturity incl NSFW', () {
    final Uri uri = Uri.parse(
      itakuImagesUrl(
        itakuImagesQueryParams(const ItakuSearchQuery(), pageSize: 30),
      ),
    );
    expect(uri.path, '/api/galleries/images/');
    expect(uri.queryParametersAll['maturity_rating'], [
      'SFW',
      'Questionable',
      'NSFW',
    ]);
    expect(uri.queryParameters['ordering'], '-date_added');
    expect(uri.query, isNot(contains('maturity_rating[]')));
  });

  test('public feed params match ratings HAR shape', () {
    // HAR 2026-12-31 09:53 CST: toggling ratings on
    // site Home, all-ratings answer 19 SFW + 2
    // Questionable + 9 NSFW of 30.
    final Map<String, Object?> params = itakuImagesQueryParams(
      const ItakuSearchQuery(),
      pageSize: 30,
    );
    expect(params['by_following'], 'false');
    expect(params['ordering'], '-date_added');
    expect(params['date_range'], '');
    expect(params['maturity_rating'], ['SFW', 'Questionable', 'NSFW']);
    expect(params['liked_status'], '');
    expect(params['text'], '');
    expect(params['use_blacklist'], 'true');
    expect(params['page'], '1');
    expect(params['page_size'], '30');
    expect(params['visibility'], ['PUBLIC']);
    // Scoped artist leg keeps profile-only works.
    final Map<String, Object?> artist = itakuImagesQueryParams(
      itakuSearchQuery('user:someone'),
      pageSize: 30,
      ownerId: 9,
    );
    expect(artist['visibility'], ['PUBLIC', 'PROFILE_ONLY']);
    expect(artist['owner'], 9);
  });

  test('dio leg asks repeated params explicitly', () {
    final String shared = File(
      'lib/shared/data/itaku.dart',
    ).readAsStringSync();
    expect(shared, contains('listFormat: ListFormat.multi'));
  });

  test('zero-nsfw dio page retries hidden seeded leg', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('outcome=nsfw-'));
    expect(client, contains('itakuImagesUrl('));
    expect(client, contains('seedWebStorage: storage'));
    // Hidden page wins only carrying NSFW; else Dio page.
    expect(client, contains('if (nsfw == 0) return page;'));
    // Cache bumped so SFW-only pages do not pose.
    final String query = File('lib/post/data/query.dart').readAsStringSync();
    expect(query, contains("'itaku-feed-1276'"));
  });
}
