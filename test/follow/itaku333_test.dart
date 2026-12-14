import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§333 Itaku HAR 2026-12-14', () {
    test('by-following query and follows profile parse', () {
      expect(itakuSearchQuery('itaku:by-following').byFollowing, isTrue);
      final follows = itakuFollowsFromProfiles({
        'results': [
          {
            'owner_username': 'artist',
            'displayname': 'Artist Name',
            'avatar_md': '/media/a.jpg',
            'you_follow': true,
          },
        ],
      });
      expect(follows.single.displayName, 'Artist Name');
      expect(follows.single.avatarUrl, 'https://itaku.ee/media/a.jpg');
      expect(follows.single.youFollow, isTrue);
    });

    test('follow toggles only when state differs, confirms JSON', () async {
      final List<String> seen = [];
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://itaku.ee'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            seen.add(options.uri.path);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: options.uri.path.endsWith('/follow/')
                    ? {'you_follow': true}
                    : {'you_follow': false},
              ),
            );
          },
        ),
      );
      final UserClient client = UserClient(
        dio: dio,
        identity: const Identity(
          id: 1,
          host: 'https://itaku.ee',
          username: 'tester',
          headers: {'Cookie': 'sessionid=TEST'},
        ),
      );
      await client.setArtistFollow(
        const User(
          id: 0,
          name: 'artist',
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: true,
      );
      expect(seen, [
        '/api/user_profiles/artist/',
        '/api/user_profiles/artist/follow/',
      ]);
    });
  });
}
