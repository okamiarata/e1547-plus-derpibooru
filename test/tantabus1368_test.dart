import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1368 (Okami, 2027-01-01 10:27 CST, Android build
/// §1344–§1351): Tantabus PhilomenaLike ok, but
/// tag_aliases.json 400 repeated, FollowSync leftover 5
/// (shining_armor) repeated and FollowServer
/// add-after-close. Same signature as Derpibooru §1366
/// (Philomena spaced tags vs e621 follow form, e621
/// alias endpoint asked of a Philomena host) plus
/// §1355 disposal — both already local, uncompiled.
/// This test pins Tantabus itself to that coverage so
/// the sister host cannot drift out of the family.
void main() {
  setUpAll(initializeTestApp);

  test('§1368 tantabus is Philomena: aliases null, no request', () async {
    expect(isPhilomenaHost('https://tantabus.ai'), isTrue);
    int calls = 0;
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://tantabus.ai'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          handler.reject(
            DioException(
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 400),
            ),
          );
        },
      ),
    );
    expect(
      await TagClient(
        dio: dio,
      ).aliases(query: {'search[antecedent_name]': 'shining_armor'}),
      isNull,
    );
    expect(calls, 0);
  });

  test('§1368 shining_armor follow matches spaced Philomena tag', () {
    final Post post = Post(
      id: 104679,
      file: null,
      sample: 'https://example.com/t.jpg',
      preview: 'https://example.com/t.jpg',
      width: 400,
      height: 400,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: const {
        'general': ['shining armor', 'safe'],
      },
      uploaderId: 0,
      uploaderName: 'artist',
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: 'title',
      sources: const [],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
    expect(post.hasTag('shining_armor'), isTrue);
    expect(post.hasTag('shining armor'), isTrue);
    expect(post.hasTag('princess_cadance'), isFalse);
  });

  test('§1368 FollowServer disposal terminal (§1355) wired', () {
    final String server = File(
      'lib/follow/data/server.dart',
    ).readAsStringSync();
    expect(server, contains('bool _disposed = false;'));
    expect(server, contains('if (_disposed || _currentSync != null) return;'));
    expect(server, contains('if (!_disposed) _syncStream.add(null);'));
    // Singles guard §1367 also stops a no-update batch
    // re-running inside one sync on any host.
    final String sync = File('lib/follow/data/sync.dart').readAsStringSync();
    expect(sync, contains('attemptedSingles'));
  });
}
