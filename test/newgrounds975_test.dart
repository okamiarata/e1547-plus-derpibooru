import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §975 (Okami 2026-12-24 14:53 CST): vote refused
/// HTTP 419 (CSRF mismatch). Token may live in the page
/// meta, page GET rotates cookies, submit is urlencoded
/// with X-CSRF-TOKEN, one bounded fresh-page retry.
void main() {
  setUpAll(initializeTestApp);
  const String pageUrl = 'https://www.newgrounds.com/portal/view/1070116';
  String page(String token) =>
      '''
<html><head><meta name="csrf-token" content="$token"></head><body>
<form method="post" action="/portal/vote/1070116">
<input type="text" name="context" value="portal">
<select name="quality"><option value="a">A</option>
<option value="b" selected>B</option></select>
<textarea name="note">hi</textarea>
<div class="vote-input"><div class="star-bar">
${[for (int v = 1; v <= 10; v++) '<input type="radio" name="vote" value="$v">'].join()}
</div></div></form></body></html>''';

  test('meta csrf + successful controls parsed', () {
    final NewgroundsVoteForm? form = newgroundsVoteFormFromPageHtml(
      page('tok1'),
      pageUrl: pageUrl,
    );
    expect(form!.csrfToken, 'tok1');
    expect(form.fieldsFor(5), containsPair('vote', '10'));
    expect(form.fields, containsPair('context', 'portal'));
    expect(form.fields, containsPair('quality', 'b'));
    expect(form.fields, containsPair('note', 'hi'));
  });

  test('419 retries once with fresh token and rotated cookies', () async {
    int gets = 0;
    int posts = 0;
    final _Adapter adapter = _Adapter((options) {
      if (options.method == 'GET') {
        gets++;
        return _html(page('tok$gets'), setCookie: 'session=fresh$gets; Path=/');
      }
      posts++;
      return posts == 1 ? _html('expired', status: 419) : _html('ok');
    });
    final Identity identity = Identity(
      id: 1,
      host: 'https://www.newgrounds.com',
      username: 'okamiarata',
      headers: const {'Cookie': 'session=stale; other=keep'},
    );
    Dio dio() =>
        Dio(BaseOptions(baseUrl: 'https://www.newgrounds.com'))
          ..httpClientAdapter = adapter;
    final PostClient client = PostClient(
      dio: dio(),
      pools: PoolClient(dio: dio(), identity: identity),
      traits: ValueNotifier<Traits>(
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
    final Post post = Post(
      id: 7,
      file: null,
      sample: null,
      preview: null,
      width: 1000,
      height: 1000,
      ext: 'mp4',
      size: 0,
      variants: null,
      tags: const {},
      uploaderId: 0,
      uploaderName: 'Diives',
      createdAt: DateTime.utc(2026),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: 'Merry Ghostmas!',
      sources: const [pageUrl],
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
    await client.newgroundsVote(post, 5);
    expect(gets, 2);
    expect(posts, 2);
    final RequestOptions retry = adapter.requests.last;
    expect(retry.headers['X-CSRF-TOKEN'], 'tok2');
    expect('${retry.headers['cookie']}', contains('session=fresh2'));
    expect('${retry.headers['cookie']}', contains('other=keep'));
    expect(retry.data, containsPair('vote', '10'));
  });
}

ResponseBody _html(String body, {int status = 200, String? setCookie}) =>
    ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
        if (setCookie != null) 'set-cookie': [setCookie],
      },
    );

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}
