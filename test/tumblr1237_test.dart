import 'dart:io';

import 'package:e1547/post/data/tumblr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1237 feed script polls for csrf, abort covers body', () {
    final script = tumblrFeedHiddenScript(
      'https://www.tumblr.com/api/v2/timeline/dashboard',
    );
    expect(script, contains('i < 16'));
    expect(script, contains('csrfToken'));
    // Body read inside the abort window.
    expect(
      script.indexOf('await res.text()'),
      lessThan(script.indexOf('clearTimeout(timer)')),
    );
  });

  test('§1237 answered runner skips fetcher leg', () {
    final src = File('lib/post/data/client.dart').readAsStringSync();
    final i = src.indexOf('§1286: session-only seed first');
    expect(i, greaterThan(0));
    final window = src.substring(i, i + 5200);
    expect(window, contains('runnerAnswered = true'));
    expect(window, contains('if (text == null && !runnerAnswered)'));
    expect(window, contains('Duration(seconds: 45)'));
  });
}
