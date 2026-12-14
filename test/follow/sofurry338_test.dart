import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§338 SoFurry HAR 2026-12-14', () {
    test('follows page parses users and pagination', () {
      final page = soFurryFollowsPage({
        'users': [
          {
            'handle': 'dark-violet',
            'username': 'Dark Violet',
            'avatarUrl': 'https://cdn.example/a.webp',
            'headline': 'Keep Furry Weird',
            'followerCount': 753,
            'isPrivate': true,
          },
          {'handle': 'BowWowArts', 'username': 'Bow_WowArts'},
          {'username': 'no-handle'},
        ],
        'page': 0,
        'hasNextPage': true,
      });
      expect(page.users.length, 2);
      expect(page.users.first.displayName, 'Dark Violet');
      expect(page.users.first.isPrivateAccount, isTrue);
      expect(page.hasNextPage, isTrue);
      expect(soFurryFollowResult({'success': true, 'isFollowing': true}), true);
      expect(soFurryFollowResult({'success': false}), isNull);
    });

    test('feed query and followed section listing', () {
      expect(soFurrySearchQuery('sofurry:feed').kind, SoFurryQueryKind.feed);
      expect(soFurrySearchQuery('following:me').kind, SoFurryQueryKind.feed);
      final FollowedSection section = followedSectionForHost(
        'https://sofurry.com',
      );
      expect(section.kind, FollowedSectionKind.listing);
      expect(section.tags, 'sofurry:feed');
    });

    test('feed page uses currentPage/lastPage, not route hasNextPage', () {
      final parsed = soFurryFeedPageFromJson({
        'features/feed/routes/feed': {
          'data': {
            'tab': 'submissions',
            'hasNextPage': false,
            'followingPreview': [
              {'id': 'preview1', 'title': 'Preview copy'},
            ],
            'submissions': {
              'total': 518,
              'perPage': 100,
              'currentPage': 1,
              'lastPage': 6,
              'data': [
                {
                  'id': 'abc123',
                  'title': 'Feed work',
                  'thumbUrl': 'https://cdn.example/t.webp',
                  'rating': 0,
                  'author': 'BowWowArts',
                  'authorName': 'Bow_WowArts',
                },
              ],
            },
          },
        },
      });
      expect(parsed.foundList, isTrue);
      expect(parsed.hasNextPage, isTrue);
      expect(parsed.posts.single.uploaderName, 'BowWowArts');
    });

    test('profile payload follow state by handle', () {
      final Object payload = {
        'profile': {
          'data': {
            'profile': {'handle': 'dark-violet', 'isFollowing': true},
          },
        },
      };
      expect(soFurryProfileIsFollowing(payload, handle: 'dark-violet'), isTrue);
      expect(soFurryProfileIsFollowing(payload, handle: 'other'), isNull);
    });

    UserClient clientWith(
      void Function(RequestOptions, RequestInterceptorHandler) onRequest,
    ) {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://sofurry.com'));
      dio.interceptors.add(InterceptorsWrapper(onRequest: onRequest));
      return UserClient(
        dio: dio,
        identity: const Identity(
          id: 1,
          host: 'https://sofurry.com',
          username: 'tester',
          headers: {'Cookie': 'session=TEST'},
        ),
      );
    }

    test('follows list paginates mode=following', () async {
      final List<String> seen = [];
      final UserClient client = clientWith((options, handler) {
        seen.add('${options.uri.path}?${options.uri.query}');
        final bool first = options.uri.queryParameters['page'] == '0';
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'users': [
                {'handle': first ? 'artist-one' : 'artist-two'},
              ],
              'page': first ? 0 : 1,
              'hasNextPage': first,
            },
          ),
        );
      });
      final List<SoFurryFollow> follows = await client.soFurryFollows();
      expect(follows.map((f) => f.handle), ['artist-one', 'artist-two']);
      expect(seen.first, contains('mode=following'));
      expect(seen.first, contains('handle=tester'));
    });

    test('private follow POSTs private:true and confirms', () async {
      final List<String> seen = [];
      Object? postData;
      final UserClient client = clientWith((options, handler) {
        seen.add('${options.method} ${options.uri.path}');
        if (options.uri.path.endsWith('.data')) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'profile': {
                  'data': {
                    'profile': {'handle': 'artist', 'isFollowing': false},
                  },
                },
              },
            ),
          );
        } else if (options.method == 'GET') {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: '<meta name="csrf-token" content="TESTCSRF">',
            ),
          );
        } else {
          postData = options.data;
          expect(options.headers['x-csrf-token'], 'TESTCSRF');
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'success': true, 'isFollowing': true},
            ),
          );
        }
      });
      expect(client.supportsArtistFollow, isTrue);
      await client.setArtistFollow(
        const User(
          id: 0,
          name: 'artist',
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: true,
        privateFollow: true,
      );
      expect(postData, {'handle': 'artist', 'private': true});
      expect(seen.last, 'POST /api/follow');
    });

    test('unfollow DELETEs and confirms isFollowing false', () async {
      Object? deleteData;
      final UserClient client = clientWith((options, handler) {
        if (options.uri.path.endsWith('.data')) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'profile': {
                  'data': {
                    'profile': {'handle': 'artist', 'isFollowing': true},
                  },
                },
              },
            ),
          );
        } else if (options.method == 'GET') {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: '<meta name="csrf-token" content="TESTCSRF">',
            ),
          );
        } else {
          deleteData = options.data;
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'success': true, 'isFollowing': false},
            ),
          );
        }
      });
      await client.setArtistFollow(
        const User(
          id: 0,
          name: 'artist',
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      expect(deleteData, {'handle': 'artist'});
    });
  });
}
