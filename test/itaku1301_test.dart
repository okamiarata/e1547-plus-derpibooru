import 'dart:io';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';
/// §1301 PC build §1286–§1299 skeleton regression.
void main() {
  test('guest retry only signed refusal, never fav', () {
    expect(itakuGuestRetryAllowed(status: 401, sessionSaved: true, fav: false), isTrue);
    expect(itakuGuestRetryAllowed(status: 403, sessionSaved: true, fav: false), isTrue);
    expect(itakuGuestRetryAllowed(status: 429, sessionSaved: true, fav: false), isFalse);
    expect(itakuGuestRetryAllowed(status: 401, sessionSaved: false, fav: false), isFalse);
    expect(itakuGuestRetryAllowed(status: 401, sessionSaved: true, fav: true), isFalse);
    expect(itakuNsfwHiddenTimeout, const Duration(seconds: 45)); // §1302
  });
  test('guest marker stripped, cache bumped', () {
    expect(File('lib/client/data/dio.dart').readAsStringSync(), contains('itakuGuestHeader'));
    expect(File('lib/post/data/client.dart').readAsStringSync(), contains('leg=guest-retry'));
    expect(File('lib/post/data/query.dart').readAsStringSync(), contains('itaku-feed-1301'));
  });
  // Enmienda §1301 (Okami 2026-12-31 13:02 CST: «si
  // cargo, solo tardo mucho»): slowness, not eternal
  // skeleton — paint a two-thirds page instead of
  // fetching another slow leg to top it up, and
  // enrich through a continuous pool, not batches.
  test('slow page paints two-thirds full, pool enriches', () {
    expect(itakuFillSatisfied(collected: 30, perPage: 30), isTrue);
    expect(itakuFillSatisfied(collected: 27, perPage: 30), isTrue);
    expect(itakuFillSatisfied(collected: 20, perPage: 30), isTrue);
    expect(itakuFillSatisfied(collected: 19, perPage: 30), isFalse);
    expect(itakuFillSatisfied(collected: 0, perPage: 30), isFalse);
    expect(itakuFillSatisfied(collected: 20, perPage: 0), isFalse);
    expect(itakuEnrichConcurrency, 8); // §1302
    final String itaku = File('lib/post/data/itaku.dart').readAsStringSync();
    expect(itaku, contains('enrichWorker'));
    expect(itaku, isNot(contains('missing.skip(start).take(4)')));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('itakuFillSatisfied('));
    expect(client, contains("'attempts': attemptsUsed"));
    expect(client, contains("'ms': itakuWatch.elapsedMilliseconds"));
  });
}
