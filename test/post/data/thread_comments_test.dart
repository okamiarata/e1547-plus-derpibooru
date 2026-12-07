import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Thread-as-comments mapping (phone batch B): Bluesky
/// replies, Twitter thread and Reddit comments all flatten
/// into comment entries where text-only entries carry no
/// media post (no empty image placeholder) and media entries
/// keep the post the Gallery viewer opens.
void main() {
  setUpAll(initializeTestApp);
  setUp(clearBlueskyPostRefs);

  Map<String, dynamic> blueskyView({
    required String rkey,
    String text = 'hello',
    bool image = false,
  }) => {
    'uri': 'at://did:plc:artist/app.bsky.feed.post/$rkey',
    'cid': 'bafy$rkey',
    'author': {
      'did': 'did:plc:artist',
      'handle': 'artist.bsky.social',
      'displayName': 'Artist',
      'avatar': 'https://cdn.bsky.app/avatar.jpg',
    },
    'record': {
      r'$type': 'app.bsky.feed.post',
      'text': text,
      'createdAt': '2026-12-01T12:00:00.000Z',
    },
    if (image)
      'embed': {
        r'$type': 'app.bsky.embed.images#view',
        'images': [
          {
            'thumb': 'https://cdn.bsky.app/thumb.jpg',
            'fullsize': 'https://cdn.bsky.app/full.jpg',
            'aspectRatio': {'width': 800, 'height': 600},
          },
        ],
      },
    'replyCount': 2,
    'likeCount': 7,
    'labels': const [],
  };

  test('bluesky thread: text replies have no media, media replies do', () {
    final List<ThreadCommentEntry> entries = blueskyThreadCommentsFromJson({
      'thread': {
        r'$type': 'app.bsky.feed.defs#threadViewPost',
        'post': blueskyView(rkey: 'root', text: 'root post', image: true),
        'replies': [
          {
            r'$type': 'app.bsky.feed.defs#threadViewPost',
            'post': blueskyView(rkey: 'text1', text: 'just words'),
            'replies': [
              {
                r'$type': 'app.bsky.feed.defs#threadViewPost',
                'post': blueskyView(
                  rkey: 'img1',
                  text: 'with art',
                  image: true,
                ),
              },
            ],
          },
          {r'$type': 'app.bsky.feed.defs#blockedPost', 'blocked': true},
        ],
      },
    });

    expect(entries, hasLength(3));
    expect(entries[0].isOriginal, isTrue);
    expect(entries[0].body, 'root post');
    expect(entries[0].authorName, 'Artist');
    expect(entries[0].authorHandle, 'artist.bsky.social');
    expect(entries[0].authorAvatarUrl, 'https://cdn.bsky.app/avatar.jpg');
    expect(entries[0].hasMedia, isTrue);

    // The bug from the phone screenshots: this reply used to
    // be an empty grid tile.
    expect(entries[1].body, 'just words');
    expect(entries[1].depth, 1);
    expect(entries[1].mediaPost, isNull);
    expect(entries[1].hasMedia, isFalse);

    expect(entries[2].body, 'with art');
    expect(entries[2].depth, 2);
    expect(entries[2].mediaPost?.file, 'https://cdn.bsky.app/full.jpg');
  });

  test('twitter thread: text tweets have no media, photo tweets do', () {
    Map<String, dynamic> status({
      required String id,
      String text = 'tweet',
      bool photo = false,
    }) => {
      'id': id,
      'text': text,
      'url': 'https://x.com/artist/status/$id',
      'author': {
        'id': '42',
        'screen_name': 'artist',
        'name': 'Artist',
        'avatar_url': 'https://pbs.twimg.com/avatar.jpg',
      },
      'likes': 5,
      'replies': 1,
      'created_timestamp': 1796570000,
      if (photo)
        'media': {
          'photos': [
            {
              'url': 'https://pbs.twimg.com/media/x.jpg?name=orig',
              'width': 800,
              'height': 600,
            },
          ],
        },
    };

    final List<ThreadCommentEntry> entries = twitterThreadCommentsFromJson({
      'thread': [
        status(id: '100', text: 'root', photo: true),
        status(id: '101', text: 'text reply'),
      ],
    }, originalId: 100);

    expect(entries, hasLength(2));
    expect(entries[0].isOriginal, isTrue);
    expect(entries[0].authorName, 'Artist');
    expect(entries[0].authorHandle, 'artist');
    expect(entries[0].authorAvatarUrl, 'https://pbs.twimg.com/avatar.jpg');
    expect(entries[0].hasMedia, isTrue);
    expect(entries[1].body, 'text reply');
    expect(entries[1].mediaPost, isNull);
  });

  test('reddit comments: nested, text-only has no media, media kept', () {
    Map<String, dynamic> comment({
      required String id,
      required String body,
      Object? replies = '',
      Map<String, dynamic>? mediaMetadata,
    }) => {
      'kind': 't1',
      'data': {
        'id': id,
        'author': 'commenter_$id',
        'body': body,
        'score': 3,
        'created_utc': 1796570000,
        'permalink': '/r/furry/comments/abc/moon/$id/',
        'replies': replies,
        'media_metadata': ?mediaMetadata,
      },
    };

    final List<ThreadCommentEntry> entries = redditCommentsFromJson([
      {
        'kind': 'Listing',
        'data': {
          'children': [
            {
              'kind': 't3',
              'data': {'id': 'abc'},
            },
          ],
        },
      },
      {
        'kind': 'Listing',
        'data': {
          'children': [
            comment(
              id: 'c1',
              body: 'nice work',
              replies: {
                'kind': 'Listing',
                'data': {
                  'children': [
                    comment(
                      id: 'c2',
                      body: 'reaction',
                      mediaMetadata: {
                        'giphy1': {
                          'status': 'valid',
                          'e': 'AnimatedImage',
                          's': {
                            'gif': 'https://i.redd.it/reaction.gif',
                            'x': 480,
                            'y': 270,
                          },
                          'p': [
                            {
                              'u': 'https://preview.redd.it/reaction.jpg',
                              'x': 320,
                              'y': 180,
                            },
                          ],
                        },
                      },
                    ),
                  ],
                },
              },
            ),
            {
              'kind': 'more',
              'data': {
                'children': ['c9'],
              },
            },
          ],
        },
      },
    ]);

    expect(entries, hasLength(2));
    expect(entries[0].authorName, 'commenter_c1');
    expect(entries[0].body, 'nice work');
    expect(entries[0].depth, 0);
    expect(entries[0].mediaPost, isNull);
    expect(entries[1].depth, 1);
    expect(entries[1].mediaPost?.file, 'https://i.redd.it/reaction.gif');
    expect(entries[1].mediaPost?.ext, 'gif');
    expect(entries[1].mediaPost!.id, isNegative);
  });
}
