import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1367 (Okami, 2027-01-01 10:22 CST, Android build
/// §1344–§1351): FurAffinity search Dio 503 repeated,
/// hidden ok, FollowSync leftover 72 repeated, alias
/// lookup UnsupportedError, FollowServer close and
/// Hidden WebView removed uncaught at teardown.
void main() {
  setUpAll(initializeTestApp);

  Post tagless() => Post(
    id: 1,
    file: null,
    sample: 'https://example.com/t.jpg',
    preview: 'https://example.com/t.jpg',
    width: 400,
    height: 400,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: const {'general': []},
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

  test('§1367 plain-tag search stamps tagless partials only', () {
    final Post stamped = stampPlainSearchTag(tagless(), 'living_latex');
    expect(stamped.hasTag('living_latex'), isTrue);
    // Colon/spaced/OR queries never stamp provenance.
    expect(stampPlainSearchTag(tagless(), 'user:artist').allTags, isEmpty);
    expect(stampPlainSearchTag(tagless(), 'living latex').allTags, isEmpty);
    expect(stampPlainSearchTag(tagless(), '~living_latex').allTags, isEmpty);
    // Tagged posts are never rewritten.
    final Post tagged = tagless().copyWith(
      tags: const {
        'general': ['real_tag'],
      },
    );
    expect(stampPlainSearchTag(tagged, 'living_latex').allTags, ['real_tag']);
  });

  test('§1367 aliases on hosts without endpoint answer null', () async {
    final TagClient tags = TagClient(
      dio: Dio(BaseOptions(baseUrl: 'https://furaffinity.net')),
    );
    expect(
      await tags.aliases(query: {'search[antecedent_name]': 'living_latex'}),
      isNull,
    );
    final String client = File('lib/tag/data/client.dart').readAsStringSync();
    final int start = client.indexOf('Future<String?> aliases({');
    final int end = client.indexOf('/// §960 Rule34', start);
    expect(client.substring(start, end), isNot(contains('throw UnsupportedError')));
  });

  test('§1367 sync guard and pending ignore wired', () {
    final String sync = File('lib/follow/data/sync.dart').readAsStringSync();
    expect(sync, contains('attemptedSingles'));
    final String web = File(
      'lib/post/data/philomena_web.dart',
    ).readAsStringSync();
    expect(web, contains('_newPending()'));
    expect(web, contains('pending.future.ignore()'));
    // §1355 FollowServer disposal already local.
    final String server = File(
      'lib/follow/data/server.dart',
    ).readAsStringSync();
    expect(server, contains('_disposed'));
  });

  test('§1367 Dio 503 cooldown: second read skips Dio', () async {
    const Identity identity = Identity(
      id: 1,
      host: 'https://furaffinity.net',
      username: 'tester',
      headers: {'Cookie': 'a=1; b=2'},
    );
    final String view = File(
      'test/post/data/fixtures/fa/view.html',
    ).readAsStringSync();
    int dioCalls = 0;
    int hiddenCalls = 0;
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          dioCalls++;
          handler.reject(
            DioException(
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 503),
              type: DioExceptionType.badResponse,
            ),
          );
        },
      ),
    );
    final PostClient client = PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: identity),
      traits: ValueNotifier(
        const Traits(
          id: 1,
          userId: null,
          denylist: [],
          homeTags: '',
          avatar: null,
          perPage: null,
        ),
      ),
      identity: identity,
      furAffinityWebReadDocument:
          ({
            required host,
            required url,
            seedCookies = const {},
            seedWebStorage = const {},
          }) async {
            hiddenCalls++;
            return view;
          },
    );
    expect((await client.get(id: 49338772)).id, 49338772);
    expect(dioCalls, 1);
    expect(hiddenCalls, 1);
    // Cooldown: hidden leg directly, Dio not re-hammered.
    expect((await client.get(id: 49338772)).id, 49338772);
    expect(dioCalls, 1);
    expect(hiddenCalls, 2);
  });
}
