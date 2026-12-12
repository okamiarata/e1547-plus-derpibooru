import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §104 (Okami 2026-12-12: "flist tarda mucho en cargar
/// ahora"): a Favorites page is 50 bookmarked characters
/// and used to await every character profile (seven
/// sequential batches of 8) before the first tile could
/// paint. The first chunk must return after ~12 profile
/// reads while the rest verify in the background, with
/// no thumbnail painting unverified (§85).
void main() {
  test('persisted profile cache paints without profile reads (§131)', () async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    SharedPreferences.setMockInitialValues({
      'flist.profileCache.v1': jsonEncode({
        for (int i = 0; i < 6; i++)
          'https://www.f-list.net/c/Perf131%20Char%20$i/': {
            't': now,
            'k': ['anal_sex'],
            'p': <String>[],
            'g': 'Male',
            's': 'Bisexual',
            'd': 'Cached wolf $i.',
          },
      }),
    });
    int profileRequests = 0;
    final _Adapter adapter = _Adapter((options) async {
      final String path = options.uri.path;
      if (path.endsWith('getBookmarks.json')) {
        return _json({
          'error': '',
          'characters': [
            for (int i = 0; i < 6; i++)
              {'character_id': '${9100 + i}', 'name': 'Perf131 Char $i'},
          ],
        });
      }
      if (path.startsWith('/c/')) profileRequests++;
      return _html('not found', status: 404);
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    const Identity identity = Identity(
      id: 1,
      host: 'www.f-list.net',
      username: 'okamiarata',
      headers: {'Cookie': 'session=abc'},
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
    );
    final List<Post> first = await client.page(
      page: 1,
      query: {'tags': 'fav:okamiarata'},
    );
    expect(first, hasLength(6));
    expect(profileRequests, 0);
    expect(first.first.tags['general'], contains('anal_sex'));
    expect(first.first.description, 'Cached wolf 0.');
  });

  test(
    'Favorites first chunk paints without awaiting all 50 profiles',
    () async {
      final Completer<void> gate = Completer<void>();
      int bookmarkRequests = 0;
      int profileRequests = 0;
      final _Adapter adapter = _Adapter((options) async {
        final String path = options.uri.path;
        if (path.endsWith('getBookmarks.json')) {
          bookmarkRequests++;
          return _json({
            'error': '',
            'characters': [
              for (int i = 0; i < 50; i++)
                {'character_id': '${9000 + i}', 'name': 'Perf104 Char $i'},
            ],
          });
        }
        if (path.startsWith('/c/')) {
          profileRequests++;
          final String name = Uri.decodeComponent(path.split('/')[2]);
          final int index = int.parse(name.split(' ').last);
          // Only the first chunk answers; the rest of the
          // raw page stays in flight behind the gate.
          if (index >= 6) await gate.future;
          final String kink = index == 3 ? 'Underage Characters' : 'Anal Sex';
          return _html(
            '<table><tr><td id="Character_FetishlistYes">'
            ' <a class="Character_Fetish">$kink</a>'
            ' </td></tr></table>',
          );
        }
        return _html('not found', status: 404);
      });
      final Dio dio = Dio()..httpClientAdapter = adapter;
      const Identity identity = Identity(
        id: 1,
        host: 'www.f-list.net',
        username: 'okamiarata',
        headers: {'Cookie': 'session=abc'},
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
      );

      // Completes while profiles 12..49 are still gated:
      // the first paint does not wait for the whole page.
      final List<Post> first = await client
          .page(page: 1, query: {'tags': 'fav:okamiarata'})
          .timeout(const Duration(seconds: 10));
      expect(first, hasLength(6));
      // The prohibited character is verified and tagged
      // before painting, so the §85 PostFilter drops it.
      expect(
        first.singleWhere((post) => post.id == -9003).tags['general'],
        contains('underage_characters'),
      );
      expect(
        first.every((post) => (post.tags['general'] ?? const []).isNotEmpty),
        isTrue,
      );
      expect(bookmarkRequests, 1);

      gate.complete();
      final List<Post> rest = [];
      for (int page = 2; rest.length < 44; page++) {
        rest.addAll(
          await client.page(page: page, query: {'tags': 'fav:okamiarata'}),
        );
      }
      // The pending queue drains the same raw page: no
      // second bookmarks fetch, nobody lost or duplicated.
      expect(first.length + rest.length, 50);
      expect({
        ...first.map((p) => p.id),
        ...rest.map((p) => p.id),
      }, hasLength(50));
      expect(bookmarkRequests, 1);
      expect(profileRequests, 50);
    },
  );

  test('detail enriches tags/description from profile (§125)', () async {
    bool fullProfile = false;
    final _Adapter adapter = _Adapter((options) async {
      final String path = options.uri.path;
      if (path.endsWith('getBookmarks.json')) {
        return _json({
          'error': '',
          'characters': [
            {'character_id': '777', 'name': 'Legoshi - Wolf'},
          ],
        });
      }
      if (path.startsWith('/c/')) {
        if (!fullProfile) return _html('<html><body>bare</body></html>');
        return _html(
          '<div><span class="taglabel">Gender:</span> Male</div>'
          '<div><span class="taglabel">Orientation:</span> Bisexual</div>'
          '<div id="tabs-1"><div class="FormattedBlock">A wolf.</div></div>'
          '<table><tr><td id="Character_FetishlistYes">'
          '<a class="Character_Fetish">Anal Sex</a>'
          '</td></tr></table>',
        );
      }
      return _html('not found', status: 404);
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    const Identity identity = Identity(
      id: 1,
      host: 'www.f-list.net',
      username: 'okamiarata',
      headers: {'Cookie': 'session=abc'},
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
    );
    final List<Post> page = await client.page(
      page: 1,
      query: {'tags': 'fav:okamiarata'},
    );
    expect(page.single.tags['general'] ?? const [], isEmpty);
    fullProfile = true;
    final Post detail = await client.get(id: page.single.id);
    expect(detail.tags['general'], contains('anal_sex'));
    expect(detail.tags['gender'], contains('male'));
    expect(detail.tags['sexuality'], contains('bisexual'));
    expect(detail.description, contains('A wolf.'));
  });

  test('sample-is-file posts are flagged for thumb placeholder (§145)', () {
    final posts = fListGalleryPostsFromBrowseHtml(
      '<a href="https://www.f-list.net/c/Wolf/"><img class="ThumbnailImage" '
      'src="https://static.f-list.net/images/charthumb/42.jpg"></a>',
    );
    // No intermediate F-List size: grid loads the sample
    // (decode capped at tile cache size) and the charthumb
    // only bridges while it arrives, never the final tile.
    expect(posts.single.sample, posts.single.file);
    expect(posts.single.preview, contains('charthumb'));
    expect(postSampleIsFile(posts.single), isTrue);
  });

  test('WildDream uploads and comic folders get the reader menu (§105)', () {
    expect(
      const PostParams(
        tags: 'user:furtyart',
      ).hasReaderMenu('www.wilddream.net'),
      isTrue,
    );
    expect(
      const PostParams(
        tags: 'user:furtyart folder:679',
      ).hasReaderMenu('www.wilddream.net'),
      isTrue,
    );
    expect(
      const PostParams(tags: 'type:comic').hasReaderMenu('wilddream.net'),
      isTrue,
    );
    // Loose uploads elsewhere keep no reader menu.
    expect(
      const PostParams(tags: 'user:furtyart').hasReaderMenu('e621.net'),
      isFalse,
    );
    expect(
      const PostParams(tags: 'dragon').hasReaderMenu('www.wilddream.net'),
      isFalse,
    );
  });
}

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

ResponseBody _html(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}
