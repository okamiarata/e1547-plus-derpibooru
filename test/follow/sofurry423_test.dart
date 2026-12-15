import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';

/// §423: SoFurry detail — Follow shows with a website
/// session even when no username is saved, tapping the
/// artist opens the profile (artist tag = handle when
/// uploaderName is missing), and the artist tag lists
/// every upload via the author gallery, not a 1-post
/// plain text search.
void main() {
  UserClient client({String? username, Map<String, String>? headers}) =>
      UserClient(
        dio: Dio(BaseOptions(baseUrl: 'https://sofurry.com')),
        identity: Identity(
          id: 1,
          host: 'https://sofurry.com',
          username: username,
          headers: headers,
        ),
      );

  test('§423 Follow session gate is the cookie, not the username', () {
    expect(
      client(
        headers: {soFurryWebsiteCookieHeader: 'session=TEST'},
      ).hasArtistFollowSession,
      isTrue,
    );
    expect(client(username: 'tester').hasArtistFollowSession, isFalse);
    expect(client().hasArtistFollowSession, isFalse);
  });

  test('§423 artist handle falls back to the artist tag', () {
    Post post({String? uploaderName}) => Post(
      id: 1,
      file: null,
      sample: null,
      preview: null,
      width: 100,
      height: 100,
      ext: 'jpg',
      size: 1,
      variants: null,
      tags: const {
        'artist': ['somewolf'],
      },
      uploaderId: 0,
      uploaderName: uploaderName,
      createdAt: DateTime(2026),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: '',
      sources: const [],
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: false,
        children: [],
      ),
    );
    expect(artistHandleFor(post()), 'somewolf');
    expect(artistHandleFor(post(uploaderName: 'otherwolf')), 'otherwolf');
  });

  test('§423 artist uploads use the paginated author gallery', () {
    final query = soFurrySearchQuery('user:somewolf');
    expect(query.kind, SoFurryQueryKind.user);
    expect(query.handle, 'somewolf');
  });
}
