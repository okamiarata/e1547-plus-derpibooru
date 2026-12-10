import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps an official-API DeviantArt comment', () {
    final comment = DeviantArtComment.fromJson({
      'commentid': 'AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE',
      'parentid': null,
      'posted': '2026-12-09T20:00:00Z',
      'replies': 1,
      'body': '<p>Hello &amp; welcome</p>',
      'likes': 4,
      'hidden': null,
      'user': {
        'userid': '11111111-2222-3333-4444-555555555555',
        'username': 'someone',
        'usericon': 'https://a.deviantart.net/avatars/s/o/someone.png',
      },
    }, postId: 1410480987);
    expect(comment.postId, 1410480987);
    expect(comment.body, 'Hello & welcome');
    expect(comment.creatorName, 'someone');
    expect(comment.avatarUrl, contains('someone.png'));
    expect(comment.score, 4);
    expect(comment.hidden, isFalse);
  });

  test('signed-in page reads comments/deviation/{uuid}', () async {
    registerDeviantArtDeviationUuid(
      1410480987,
      'AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE',
    );
    final adapter = _FakeAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final store = DeviantArtSessionStore(
      headers: DeviantArtSession(
        username: 'okamiarata',
        userId: 'u1',
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        scopes: deviantArtReadScopes,
      ).toHeaders(),
    );
    final client = CommentClient(
      dio: dio,
      identity: const Identity(
        id: 1,
        host: 'https://deviantart.com',
        username: 'okamiarata',
        headers: null,
      ),
      deviantArtSession: store,
    );
    final comments = await client.page(
      page: 1,
      query: {'search[post_id]': '1410480987'},
    );
    expect(comments.single.body, 'Nice work');
    expect(
      adapter.requests.single.uri.path,
      endsWith('/comments/deviation/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE'),
    );
    expect(adapter.requests.single.uri.queryParameters['offset'], '0');
  });

  test('guest page says sign-in instead of a dead end', () async {
    final client = CommentClient(
      dio: Dio(),
      identity: const Identity(
        id: 1,
        host: 'https://deviantart.com',
        username: null,
        headers: null,
      ),
    );
    await expectLater(
      client.page(query: {'search[post_id]': '1410480987'}),
      throwsA(predicate((Object e) => e.toString().contains('need sign-in'))),
    );
  });
}

class _FakeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({
        'has_more': false,
        'total': 1,
        'thread': [
          {
            'commentid': 'AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE',
            'posted': '2026-12-09T20:00:00Z',
            'body': 'Nice work',
            'likes': 0,
            'hidden': null,
            'user': {'username': 'someone'},
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
