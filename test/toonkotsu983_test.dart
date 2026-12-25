import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final String client = File('lib/post/data/client.dart').readAsStringSync();

  test('§983 hidden-leg cooldown is per leg kind', () {
    expect(
      client,
      contains('final Map<bool, DateTime> _toonkotsuWebViewRefusedAt = {};'),
    );
    expect(client, contains('_toonkotsuWebViewRefusedAt[rsc]'));
    expect(
      client,
      contains('_toonkotsuWebViewRefusedAt[rsc] = DateTime.now()'),
    );
    // A solved leg forgets both cooldowns.
    expect(
      '_toonkotsuWebViewRefusedAt.clear()'.allMatches(client).length,
      greaterThanOrEqualTo(2),
    );
  });

  test('§983 Latest document fallback is never budget-gated', () {
    final int start = client.indexOf('§983: always tried');
    expect(start, greaterThan(0));
    final String section = client.substring(start, start + 900);
    expect(section, contains("'/latest'"));
    expect(section, isNot(contains('homeBudgetSpent')));
    // The browse last fallback stays budget-gated (§926).
    expect(client, contains('§737 last fallback'));
  });
}
