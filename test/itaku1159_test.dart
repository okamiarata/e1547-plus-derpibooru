import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1159 (Okami 2026-12-29 13:51 CST, PC): Itaku like
/// refused + slow pagination.
void main() {
  test('like headers carry site XHR shape and CSRF', () {
    final Map<String, String> h = itakuLikeHeaders(
      {'Cookie': 'sessionid=abc; csrftoken=xyz'},
      postId: 42,
    );
    expect(h['Referer'], 'https://itaku.ee/images/42');
    expect(h['Origin'], 'https://itaku.ee');
    expect(h['X-Requested-With'], 'XMLHttpRequest');
    expect(h['x-csrftoken'], 'xyz');
    expect(itakuLikeHeaders(null, postId: 1), isNot(contains('x-csrftoken')));
  });

  test('hidden script tries storage token inside page', () {
    final String s = itakuLikeHiddenScript(postId: 42, like: true);
    expect(s, contains('localStorage'));
    expect(s, contains('Authorization'));
    expect(s, contains('liked_by_you'));
  });

  test('exception carries status for log', () {
    expect(const ItakuException('x', status: 403).status, 403);
  });
}
