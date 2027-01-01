import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1320 PC Itaku still no NSFW (build §1300–§1309).
void main() {
  test('started hidden leg is awaited when Dio has no NSFW', () {
    expect(
      itakuAwaitHiddenNsfw(hiddenStarted: true, dioHasNsfw: false),
      isTrue,
    );
    expect(
      itakuAwaitHiddenNsfw(hiddenStarted: true, dioHasNsfw: true),
      isFalse,
    );
    expect(
      itakuAwaitHiddenNsfw(hiddenStarted: false, dioHasNsfw: false),
      isFalse,
    );
  });

  test('hidden cap covers desktop readiness plus script fetch', () {
    expect(itakuNsfwHiddenTimeout, const Duration(seconds: 45));
    expect(itakuNsfwHiddenCooldown, const Duration(minutes: 2));
  });

  test('post-Dio gate does not re-run eligibility with tried flag', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    final int leg = client.indexOf('Future<ItakuSearchPage> _itakuSearchPageLeg');
    final int awaitGate = client.indexOf('itakuAwaitHiddenNsfw(', leg);
    expect(leg, greaterThan(0));
    expect(awaitGate, greaterThan(leg));
    // Eligibility runs once, before Dio; the post-Dio
    // section must not consult _itakuNsfwHiddenTried again.
    final String postDio = client.substring(
      client.indexOf('final ItakuSearchPage page = await itakuSearchPage(', leg),
      client.indexOf('final String envelope = await startedHiddenRun;', leg),
    );
    expect(postDio, isNot(contains('alreadyTried')));
    expect(postDio, contains('startedHiddenRun = hiddenRun')) ;
  });
}
