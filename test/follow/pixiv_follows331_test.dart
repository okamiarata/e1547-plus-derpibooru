import 'package:e1547/post/data/pixiv.dart';
import 'package:e1547/shared/data/media_headers.dart';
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

  test('§347 avatar pximg needs Pixiv Referer; no_profile = fallback', () {
    expect(mediaHttpHeaders('https://i.pximg.net/user-profile/img/a.jpg'), {
      'Referer': 'https://www.pixiv.net/',
    });
    final page = pixivFollowingPage({
      'body': {
        'total': 1,
        'users': [
          {
            'userId': '9',
            'userName': 'NoPic',
            'profileImageUrl':
                'https://s.pximg.net/common/images/no_profile.png',
            'profileImageSmallUrl':
                'https://s.pximg.net/common/images/no_profile_s.png',
          },
        ],
      },
    });
    expect(page.users.single.avatarUrl, isNull);
  });

  test('§348 discovery users suggested order + followed state', () {
    final users = pixivSuggestedUsers({
      'body': {
        'users': [
          {
            'userId': '2',
            'name': 'Second',
            'pixivId': 'second',
            'imageBig': 'https://i.pximg.net/b.jpg',
            'isFollowed': true,
          },
          {
            'userId': '1',
            'name': 'First',
            'image': 'https://i.pximg.net/a.jpg',
            'isFollowed': false,
          },
        ],
        'recommendedUsers': [
          {'userId': '1'},
          {'userId': '2'},
        ],
      },
    });
    expect(users.map((u) => u.userName), ['First', 'Second']);
    expect(users.first.isFollowed, isFalse);
    expect(users.last.isFollowed, isTrue);
    expect(users.last.avatarUrl, 'https://i.pximg.net/b.jpg');
  });
}
