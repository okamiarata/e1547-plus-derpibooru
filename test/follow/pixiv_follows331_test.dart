import 'package:e1547/post/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§331 following page parses users, avatar, total', () {
    final page = pixivFollowingPage({
      'error': false,
      'body': {
        'total': 194,
        'users': [
          {
            'userId': '123',
            'userName': 'Artist',
            'pixivId': 'artist_id',
            'profileImageUrl': 'https://i.pximg.net/a.png',
            'following': true,
          },
          {'userId': 'x', 'userName': 'Bad'},
        ],
      },
    });
    expect(page.total, 194);
    expect(page.users, hasLength(1));
    expect(page.users.single.userId, 123);
    expect(page.users.single.pixivId, 'artist_id');
    expect(page.users.single.avatarUrl, 'https://i.pximg.net/a.png');
  });
}
