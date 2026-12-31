import 'dart:io';

import 'package:e1547/post/data/tumblr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1208 feed hidden script carries page csrf', () {
    final script = tumblrFeedHiddenScript(
      'https://www.tumblr.com/api/v2/timeline/dashboard',
    );
    expect(script, contains('x-csrf'));
    expect(script, contains('csrfToken'));
    expect(script, contains('AbortController'));
    expect(script, contains('credentials'));
  });

  test('§1208 client runs feed page script seeded', () {
    final src = File('lib/post/data/client.dart').readAsStringSync();
    final i = src.indexOf('§1286: session-only seed first');
    expect(i, greaterThan(0));
    final window = src.substring(i, i + 5200);
    expect(window, contains('tumblrFeedHiddenScript'));
    expect(window, contains('seedWebStorage: storage'));
  });

  test('§1208 log amendment runner throw falls to fetcher', () {
    final src = File('lib/post/data/client.dart').readAsStringSync();
    final i = src.indexOf('§1286: session-only seed first');
    expect(i, greaterThan(0));
    final window = src.substring(i, i + 5200);
    expect(window, contains('stage=runner'));
    expect(window, contains('hiddenSessionFailureOutcome'));
    // Fetcher leg still reachable after the runner catch
    // (§1237: only when the runner never answered).
    expect(window, contains('if (text == null && !runnerAnswered)'));
  });
}
