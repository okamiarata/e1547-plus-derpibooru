// ignore_for_file: missing_whitespace_between_adjacent_strings
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tailspace personal feed HARs (2026-12-10): initial page is
/// `browse-feed.data` (turbo-stream, `hasMorePosts`), scroll
/// pages through `/api/get-feed-paginated?page=N`
/// (`hasNextPage`). Comic updates carry the exact new page
/// token, so Open post lands on that page and Open pool on
/// the comic link without the fragment.
void main() {
  const String firstPage =
      '[{"_55":1},{"_54":2},{"_4":3,"_49":5,"_51":50,"_53":52},true,'
      '"isLoggedIn",[6],{"_8":7,"_10":9,"_12":11,"_14":13,"_16":15,'
      '"_18":17,"_48":19},1001,"id","comic-update","postType",'
      '"explicit","rating",["D",1765000000000],"releasedAt",[],"tags",'
      '[],"media",{"_21":20,"_23":22,"_25":24,"_27":26,"_47":28},'
      '6056,"comicId","Example Comic","comicName","Example Comic",'
      '"comicSlug",2,"pageCount",[29,38],{"_31":30,"_33":32,"_35":34,'
      '"_37":36},"pageB","token",12,"pageNumber","jpg","fileType",'
      'false,"isAnimated",{"_40":39,"_42":41,"_44":43,"_46":45},'
      '"pageA","token",11,"pageNumber","jpg","fileType",false,'
      '"isAnimated","pages","comicUpdate","posts",true,"hasMorePosts",'
      '"https://pics.tailspace.com","PAGES_PATH","data",'
      '"routes/pages/browse/BrowseFeedPage"]';

  test('browse-feed.data comic update keeps exact page identity', () {
    final TailspaceFeedPage? page = tailspaceFeedPageFromData(firstPage);
    expect(page, isNotNull);
    expect(page!.hasMore, isTrue);
    expect(page.items, hasLength(1));
    final item = page.items.single;
    expect(item.title, 'Example Comic');
    expect(item.summary, 'Comic update • 2 pages');
    // First page by pageNumber, not list order or mini cover.
    expect(item.imageUrl, 'https://pics.tailspace.com/comics/6056/pageA.jpg');
    expect(item.link, 'https://tailspace.com/c/Example%20Comic#page-pageA');
    expect(item.nsfw, isTrue);
    expect(item.published, isNotNull);
  });

  test('fetch pages sequentially and dedupes overlap', () async {
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()..httpClientAdapter = _Adapter(requests, firstPage);
    final items = await fetchTailspaceFeed(cookie: 'session=test', dio: dio);
    expect(requests.map((r) => r.uri.path), [
      '/browse-feed.data',
      // HAR tailspace-open-feed 2026-12-11: no `.data` suffix.
      '/api/get-feed-paginated',
    ]);
    expect(requests.last.uri.queryParameters['page'], '2');
    expect(items, hasLength(2));
    expect(items.first.link, contains('#page-pageA'));
    expect(items.last.link, 'https://tailspace.com/artist/artist1/post/42');
    expect(
      items.last.imageUrl,
      'https://pics.tailspace.com/post-media/postToken.jpg',
    );
  });

  test('post tiptap description flattens, comic text unchanged', () {
    // Phone evidence 2026-12-10 (capture 1000115323): post
    // cards showed raw tiptap JSON, comic updates were fine.
    final TailspaceFeedPage? page = tailspaceFeedPageFromData(
      jsonEncode({
        'posts': [
          {
            'id': 43,
            'postType': 'post',
            'title': 'Tentacle mess',
            'description':
                '{"type":"doc","content":[{"type":"paragraph","content":'
                '[{"type":"text","text":"Naughty, naughty tentacles! "},'
                '{"type":"text","text":"Undressing the cute pony..."}]},'
                '{"type":"paragraph","content":'
                '[{"type":"text","text":"Second paragraph."}]}]}',
            'rating': 'explicit',
            'creator': {'username': 'artist1'},
            'media': [
              {'token': 'postToken', 'fileType': 'jpg'},
            ],
            'tags': ['example'],
          },
        ],
        'hasMorePosts': false,
      }),
    );
    expect(page, isNotNull);
    expect(
      page!.items.single.summary,
      'Naughty, naughty tentacles! Undressing the cute pony...\n\n'
      'Second paragraph.',
    );
    expect(page.items.single.summary, isNot(contains('"type"')));
    // Plain comic/plain descriptions pass through unchanged.
    expect(tailspaceDescriptionText('Comic update'), 'Comic update');
    expect(
      tailspaceDescriptionText({
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'Decoded map'},
            ],
          },
        ],
      }),
      'Decoded map',
    );
  });

  test('feed post link is a publication, resolved with session', () async {
    // Phone evidence 2026-12-11: a Tailspace post from Feeds
    // opened in the embedded browser while Gallery opened it
    // fine — the post link was not a publication link at all.
    const String link = 'https://tailspace.com/artist/artist1/post/42';
    final parsed = parseCharacterPublicationLink(link);
    expect(parsed?.kind, 'tailspace');
    expect(parsed?.id, tailspacePostSyntheticId(42));

    final List<RequestOptions> requests = [];
    final Dio dio = Dio()..httpClientAdapter = _PostAdapter(requests);
    final PublicationLinkResolution resolution = await resolvePublicationLink(
      link,
      dio: dio,
      tailspaceCookie: 'session=test',
    );
    expect(resolution, isA<PublicationLinkResolved>());
    final post = (resolution as PublicationLinkResolved).post;
    expect(post.id, tailspacePostSyntheticId(42));
    expect(post.file, contains('post-media/postToken'));
    expect(requests.single.uri.path, '/artist/artist1/post/42');
    expect(requests.single.headers['Cookie'], 'session=test');
  });

  test('comic link without page images reads .data like Gallery', () async {
    // Pools loaded from Feeds but not Gallery: both routes now
    // share fetchTailspaceComicPosts (HTML, then `.data`).
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()..httpClientAdapter = _PostAdapter(requests);
    final PublicationLinkResolution resolution = await resolvePublicationLink(
      'https://tailspace.com/c/Example%20Comic',
      dio: dio,
      tailspaceCookie: 'session=test',
    );
    expect(resolution, isA<PublicationLinkResolved>());
    final post = (resolution as PublicationLinkResolved).post;
    expect(post.id, 6056);
    expect(post.relationships.children, hasLength(2));
    expect(requests.map((r) => r.uri.path), [
      '/c/Example%20Comic',
      '/c/Example%20Comic.data',
    ]);
    expect(
      requests.every((r) => r.headers['Cookie'] == 'session=test'),
      isTrue,
    );
  });

  test('login shell is not a structured feed page', () {
    expect(
      tailspaceFeedPageFromData(
        jsonEncode({'posts': [], 'hasMorePosts': false, 'isLoggedIn': false}),
      ),
      isNull,
    );
    expect(tailspaceFeedPageFromData('<html>log in</html>'), isNull);
  });
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.requests, this.firstPage);

  final List<RequestOptions> requests;
  final String firstPage;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String body = options.uri.path == '/browse-feed.data'
        ? firstPage
        : jsonEncode({
            // HAR 2026-12-11 paginated shape.
            'success': true,
            'error': null,
            'data': {
              'posts': [
                {
                  'id': 1001,
                  'postType': 'comic-update',
                  'rating': 'explicit',
                  'releasedAt': 1765000000000,
                  'comicUpdate': {
                    'comicId': 6056,
                    'comicName': 'Example Comic',
                    'comicSlug': 'Example Comic',
                    'pageCount': 2,
                    'pages': [
                      {
                        'token': 'pageA',
                        'pageNumber': 11,
                        'fileType': 'jpg',
                        'isAnimated': false,
                      },
                    ],
                  },
                },
                {
                  'id': 42,
                  'postType': 'post',
                  'title': 'Regular post',
                  'rating': 'safe-ish',
                  'creator': {'username': 'artist1'},
                  'media': [
                    {'token': 'postToken', 'fileType': 'jpg'},
                  ],
                  'tags': ['example'],
                },
              ],
              'hasNextPage': false,
            },
          });
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _PostAdapter implements HttpClientAdapter {
  _PostAdapter(this.requests);

  final List<RequestOptions> requests;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String path = options.uri.path;
    final String body = switch (path) {
      '/artist/artist1/post/42' =>
        '<html><head><meta property="og:title" content="Regular post">'
            '</head><body><h1>Regular post</h1>'
            '<img src="https://pics.tailspace.com/post-media/postToken.jpg">'
            '</body></html>',
      '/c/Example%20Comic.data' =>
        '[{"_1": 2}, "pages", [3, 13], '
            '{"_4": 5, "_6": 7, "_8": 9, "_10": 11}, "token", "aaa111", '
            '"pageNumber", 1, "widthPx", 800, "heightPx", 1200, 1200, '
            '{"_4": 14, "_6": 15, "_8": 16, "_10": 17}, "bbb222", 2, '
            '700, 1000]',
      _ =>
        '<html><head><script type="application/ld+json">'
            '{"@type":"Comic","name":"Example Comic",'
            '"url":"https://tailspace.com/c/Example%20Comic",'
            '"image":"https://pics.tailspace.com/comics/6056/'
            'thumbnail-3x.jpg","author":{"name":"artist1"},'
            '"description":"desc","datePublished":"2026-01-01"}'
            '</script></head><body>2 pages Rating Explicit</body></html>',
    };
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
