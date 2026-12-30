import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1201 (Okami 2026-12-30 12:54 CST): Newgrounds
/// artist detail showed only Subscribe (local), no
/// Follow. The real fan/follow form the profile page
/// serves is discovered and submitted as-is (§938).
void main() {
  setUpAll(initializeTestApp);

  const String pageUrl = 'https://quest101.newgrounds.com/';

  test('follow form discovered, fave/vote forms skipped', () {
    final form = newgroundsFollowFormFromPageHtml('''
<html><head><meta name="csrf-token" content="tok1201"></head><body>
<a href="/followers">123 Followers</a>
<form method="post" action="/favorites/add/1" class="favorite-form">
  <button type="submit">Add to favorites</button>
</form>
<form method="post" action="/social/follow/quest101" class="follow-form">
  <input type="hidden" name="_token" value="ftok">
  <button type="submit" name="follow" value="1">Follow</button>
</form>
</body></html>''', pageUrl: pageUrl);
    expect(form, isNotNull);
    expect(form!.action, 'https://quest101.newgrounds.com/social/follow/quest101');
    expect(form.alreadyFollowing, isFalse);
    expect(form.fields['_token'], 'ftok');
    expect(form.csrfToken, 'ftok');
  });

  test('unfollow form reads already following', () {
    final form = newgroundsFollowFormFromPageHtml('''
<form method="post" action="/social/unfollow/quest101">
  <button type="submit">Unfollow</button>
</form>''', pageUrl: pageUrl);
    expect(form?.alreadyFollowing, isTrue);
  });

  test('ajax fan button discovered with meta csrf', () {
    final form = newgroundsFollowFormFromPageHtml('''
<html><head><meta name="csrf-token" content="tok1201"></head><body>
<button data-url="/social/fan/quest101" data-method="post">Become a Fan</button>
</body></html>''', pageUrl: pageUrl);
    expect(form?.action, 'https://quest101.newgrounds.com/social/fan/quest101');
    expect(form?.csrfToken, 'tok1201');
    expect(form?.alreadyFollowing, isFalse);
  });

  test('guest page with only followers link yields no form', () {
    expect(
      newgroundsFollowFormFromPageHtml(
        '<a href="/followers">Followers</a><a href="/following">Following</a>',
        pageUrl: pageUrl,
      ),
      isNull,
    );
  });

  test('HAR route wins over favourite veto, POST to follow', () {
    final form = newgroundsFollowFormFromPageHtml('''
<html><head><meta name="csrf-token" content="tok1201"></head><body>
<button class="fave-btn" data-url="/favorites/users/4242/follow">Follow</button>
</body></html>''', pageUrl: pageUrl);
    expect(
      form?.action,
      'https://www.newgrounds.com/favorites/users/4242/follow',
    );
    expect(form?.method, 'POST');
    expect(form?.alreadyFollowing, isFalse);
    expect(form?.csrfToken, 'tok1201');
    expect(form?.fields, isEmpty);
  });

  test('HAR route active button reads following, DELETE verb', () {
    final form = newgroundsFollowFormFromPageHtml('''
<button class="fave-btn active" data-url="/favorites/users/4242/follow">Following</button>''', pageUrl: pageUrl);
    expect(form?.alreadyFollowing, isTrue);
    expect(form?.method, 'DELETE');
  });
}
