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
      '/api/get-feed-paginated.data',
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
