import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1204 HARs (Okami 2026-12-30, values redacted):
/// likeArtwork/shareArtwork toggles on
/// ptvintern.picarto.tv/ptvapi answering status success
/// + data JSON {likes, liked} / {shares, post};
/// updatefollowChannel with desired follow state.
void main() {
  setUpAll(initializeTestApp);

  test('artwork row preserves real ids for the mutations', () {
    final Post? post = picartoPostFromArtwork({
      'id': 'artwork-1204',
      'title': 'Work',
      'category': 'Creative',
      'default_image': {'name': 'work.png', 'width': 10, 'height': 10},
      'channel': {'id': 42, 'name': 'Artist'},
      'likes': 3,
      'liked': true,
    });
    expect(post, isNotNull);
    expect(post!.isFavorited, isTrue);
    expect(post.favCount, 3);
    final PicartoArtworkRef? ref = picartoArtworkRefForPostId(post.id);
    expect(ref?.artworkId, 'artwork-1204');
    expect(ref?.channelId, 42);
    expect(picartoKnownChannelId('artist'), 42);
  });

  test('mutation payloads match the HAR shapes', () {
    expect(picartoLikeMutation('a1')['variables'], {
      'input': {'artwork_id': 'a1'},
    });
    expect(
      picartoShareMutation('a1')['query'] as String,
      contains('shareArtwork'),
    );
    final Map<String, Object?> follow = picartoFollowMutation(
      42,
      follow: false,
    );
    expect(follow['operationName'], 'UpdatefollowChannel');
    expect(follow['variables'], {'channelId': 42, 'follow': false});
  });

  test('toggle answers parse inner data JSON', () {
    final like = picartoToggleResult({
      'data': {
        'likeArtwork': {
          'status': 'success',
          'data': jsonEncode({'likes': 1, 'liked': true}),
        },
      },
    }, 'likeArtwork');
    expect(like.status, 'success');
    expect(like.active, isTrue);
    expect(like.count, 1);
    final share = picartoToggleResult({
      'data': {
        'shareArtwork': {
          'status': 'success',
          'data': jsonEncode({'shares': 0, 'post': false}),
        },
      },
    }, 'shareArtwork');
    expect(share.active, isFalse);
    expect(share.count, 0);
  });

  test('like/repost/follow write with saved session only', () async {
    final _FakeAdapter adapter = _FakeAdapter([
      _body({
        'data': {
          'likeArtwork': {
            'status': 'success',
            'data': jsonEncode({'likes': 2, 'liked': true}),
          },
        },
      }),
      _body({
        'data': {
          'shareArtwork': {
            'status': 'success',
            'data': jsonEncode({'shares': 1, 'post': true}),
          },
        },
      }),
      _body({
        'data': {
          'updatefollowChannel': {'status': 'success'},
        },
      }),
    ]);
    final Dio dio = Dio()..httpClientAdapter = adapter;
    const Map<String, String> headers = {'Cookie': 'session=abc'};
    const PicartoArtworkRef ref = PicartoArtworkRef(
      artworkId: 'artwork-1204',
      channelName: 'Artist',
      channelId: 42,
    );
    final like = await picartoSetArtworkLike(
      dio,
      ref: ref,
      like: true,
      headers: headers,
    );
    expect(like.active, isTrue);
    final repost = await picartoToggleArtworkRepost(
      dio,
      ref: ref,
      headers: headers,
    );
    expect(repost.active, isTrue);
    await picartoSetChannelFollow(
      dio,
      channelId: 42,
      follow: true,
      headers: headers,
    );
    expect(adapter.requests.length, 3);
    for (final RequestOptions req in adapter.requests) {
      expect(req.uri.host, 'ptvintern.picarto.tv');
      expect(req.uri.path, '/ptvapi');
      expect(req.headers['Cookie'], 'session=abc');
    }
    // Guest never fires a write.
    await expectLater(
      picartoSetArtworkLike(dio, ref: ref, like: true, headers: null),
      throwsUnsupportedError,
    );
    expect(adapter.requests.length, 3);
  });
}

ResponseBody _body(Object data) => ResponseBody.fromString(
  jsonEncode(data),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.bodies);
  final List<ResponseBody> bodies;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return bodies.removeAt(0);
  }

  @override
  void close({bool force = false}) {}
}
