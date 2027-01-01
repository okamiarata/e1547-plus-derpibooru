import 'dart:io';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';
/// §1302 PC scroll slow + no NSFW.
void main() {
  test('hidden NSFW leg realistic cap, short cooldown', () {
    expect(itakuNsfwHiddenTimeout, const Duration(seconds: 45));
    expect(itakuNsfwHiddenCooldown, const Duration(minutes: 2));
    expect(itakuEnrichConcurrency, 8);
  });
  test('hidden leg starts parallel with Dio', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    final int hidden = client.indexOf('hiddenRun = earlyRunner(');
    final int dioLeg = client.indexOf('final ItakuSearchPage page = await itakuSearchPage(');
    expect(hidden, greaterThan(0));
    expect(dioLeg, greaterThan(hidden));
    expect(client, contains('await startedHiddenRun'));
  });
}
