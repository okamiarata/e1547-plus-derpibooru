import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §711 (Okami 2026-12-19 00:11 CST): Newgrounds
/// session confirmed, then 404 — Gallery must read the
/// signed-in /social cards, not ask to sign in again.
void main() {
  setUpAll(initializeTestApp);

  test('§711 session cookie detection ignores guest jars', () {
    expect(newgroundsHasSessionCookie(null), isFalse);
    expect(
      newgroundsHasSessionCookie({'Cookie': 'cf_clearance=x; _ga=y'}),
      isFalse,
    );
    expect(
      newgroundsHasSessionCookie({'cookie': 'cf_clearance=x; ng_session=z'}),
      isTrue,
    );
  });

  test('§711 social cards parse into posts', () {
    final List<Post> posts = newgroundsPostsFromSocialHtml('''
      <div><a href="https://artist.newgrounds.com">artist</a>
      <a href="/portal/view/123"><img src="https://img.ngfiles.com/a.jpg" alt="Cool Movie"></a></div>
      <div><a href="/art/view/artist/cool-art">Cool Art</a></div>
      <a href="/portal/view/123">dup</a>
      <a href="/social">not a submission</a>
    ''');
    expect(posts, hasLength(2));
    expect(
      posts.first.sources.single,
      'https://www.newgrounds.com/portal/view/123',
    );
    expect(posts.first.preview, 'https://img.ngfiles.com/a.jpg');
    expect(posts.last.description, 'Cool Art');
  });
}
