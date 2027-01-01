import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1321 (Okami 2026-12-31 18:15 CST PC log): hidden
/// read failed-timeout at the 30s caller bound
/// (seeded=9 storage=0), runner internal 40s.
void main() {
  test('§1321 caller bounds cover readiness + script', () {
    expect(pawpalzHiddenRunnerTimeout.inSeconds, greaterThan(40));
    expect(pawpalzLikeHiddenRunnerTimeout.inSeconds, greaterThan(40));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('.timeout(pawpalzHiddenRunnerTimeout)'));
    expect(client, contains('.timeout(pawpalzLikeHiddenRunnerTimeout)'));
  });

  test('§1321 saved token skips poll, abort covers body', () {
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved',
    );
    expect(script, contains('!candidates.length && !saved'));
    expect(
      script.indexOf('body = await res.text()'),
      lessThan(script.indexOf('clearTimeout(timer)')),
    );
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1321.js')
      ..writeAsStringSync('async function run(post) {\n$script\n}');
    expect(Process.runSync('node', ['--check', tmp.path]).exitCode, 0);
  });

  test('§1321 like abort covers json, script parses', () {
    final String script = pawpalzLikeHiddenScript(
      type: 'photo',
      itemId: 1,
      like: true,
      savedToken: 'saved',
    );
    expect(
      script.indexOf('await res.json()'),
      lessThan(script.indexOf('clearTimeout(timer)')),
    );
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1321_like.js')
      ..writeAsStringSync('async function run(post) {\n$script\n}');
    expect(Process.runSync('node', ['--check', tmp.path]).exitCode, 0);
  });
}
