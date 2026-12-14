import 'package:e1547/post/data/weasyl.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§330 follow form states from profile page', () {
    expect(
      weasylFollowForm(
        '<form method="post" action="/followuser">'
        '<input type="hidden" name="userid" value="26752">'
        '<input type="hidden" name="action" value="follow">'
        '<button>Follow</button></form>',
      ),
      (userId: 26752, following: false),
    );
    expect(
      weasylFollowForm(
        '<form action="/followuser">'
        '<input name="userid" value="26752">'
        '<input name="action" value="unfollow">'
        '<button>Following</button></form>',
      )?.following,
      isTrue,
    );
    expect(weasylFollowForm('<p>guest</p>'), isNull);
  });

  test('§330 following list parses user links + avatars, dedupes', () {
    final follows = weasylFollowingHtml(
      '<a href="/~gholdengo"><img src="https://cdn.weasyl.com/a.png">g</a>'
      '<a href="/~gholdengo">again</a>'
      '<a href="/~okamiarata">me</a>'
      '<a href="/~cory">cory</a>',
      exclude: 'okamiarata',
    );
    expect(follows.map((f) => f.username), ['gholdengo', 'cory']);
    expect(follows.first.avatarUrl, 'https://cdn.weasyl.com/a.png');
  });

  test('§330 favorites ids from thumbnail grid', () {
    expect(
      weasylFavoritesHtml(
        '<a href="/~kainik/submissions/2636998/x">'
        '<a href="/submission/123/y">',
      ),
      [2636998, 123],
    );
  });

  test('§330 session proof needs cookie + page proof', () {
    expect(hasWeasylSession({'Cookie': 'cf_clearance=x'}), isFalse);
    expect(hasWeasylSession({'Cookie': 'session=abc'}), isTrue);
    expect(
      weasylCaptureSessionReady(
        cookies: {'session': 'abc'},
        pageHtml: '<a href="/logout">Log out</a>',
      ),
      isTrue,
    );
    expect(
      weasylCaptureSessionReady(
        cookies: {'session': 'abc'},
        pageHtml: '<p>guest</p>',
        expectedUsername: 'okamiarata',
      ),
      isFalse,
    );
  });
}
