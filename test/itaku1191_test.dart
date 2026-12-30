import 'dart:convert';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1191 (Okami 2026-12-30 11:51 CST, PC build
/// §1162–§1189): Itaku like and Favorites still
/// refused; hidden legs seeded cookies only while the
/// SPA token can live in Web Storage.
void main() {
  amendment1191Log();
  test('starred url mirrors the Dio favorites query', () {
    final Uri uri = Uri.parse(
      itakuStarredUrl(starsOf: 7, pageSize: 30, cursor: 'abc'),
    );
    expect(uri.host, 'itaku.ee');
    expect(uri.path, '/api/galleries/images/user_starred_imgs/');
    expect(uri.queryParameters['stars_of'], '7');
    expect(uri.queryParameters['ordering'], '-like_date');
    expect(uri.queryParameters['cursor'], 'abc');
    expect(uri.queryParametersAll['maturity_rating'], [
      'SFW',
      'Questionable',
      'NSFW',
    ]);
  });

  test('starred hidden script scans storage token in-page', () {
    final String s = itakuStarredHiddenScript('https://itaku.ee/x');
    expect(s, contains('localStorage'));
    expect(s, contains('Authorization'));
    expect(s, contains('credentials'));
  });

  test('starred envelope parses only ok payloads', () {
    final String ok = jsonEncode({
      'outcome': 'ok',
      'status': 200,
      'body': jsonEncode({'results': []}),
    });
    expect(itakuStarredHiddenOutcome(ok).data, isA<Map>());
    final String bad = jsonEncode({
      'outcome': 'failed-status',
      'status': 403,
      'body': '',
    });
    final hidden = itakuStarredHiddenOutcome(bad);
    expect(hidden.outcome, 'failed-status');
    expect(hidden.status, 403);
    expect(hidden.data, isNull);
    expect(itakuStarredHiddenOutcome('junk').outcome, 'error');
  });
}

void amendment1191Log() {
  test('log amendment: hidden fetches are bounded', () {
    final String like = itakuLikeHiddenScript(postId: 7, like: true);
    expect(like, contains('AbortController'));
    expect(like, contains('timedFetch'));
    expect(
      itakuLikeHiddenOutcome('{"outcome":"timeout","status":0}'),
      'timeout',
    );
    final String starred = itakuStarredHiddenScript('https://itaku.ee/x');
    expect(starred, contains('AbortController'));
    expect(starred, contains('signal: ctl.signal'));
  });
}
