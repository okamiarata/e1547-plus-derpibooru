import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1326 preview tier is >=500px, never smallest', () {
    final media = [
      {'url': 'https://media.example/75.jpg', 'width': 75, 'height': 75},
      {'url': 'https://media.example/250.jpg', 'width': 250, 'height': 250},
      {'url': 'https://media.example/540.jpg', 'width': 540, 'height': 540},
      {'url': 'https://media.example/1280.jpg', 'width': 1280, 'height': 1280},
    ];
    expect(tumblrPreviewUrlFromMedia(media), 'https://media.example/540.jpg');
    // Nothing adequate: largest available wins.
    expect(
      tumblrPreviewUrlFromMedia(media.take(2).toList()),
      'https://media.example/250.jpg',
    );

    final parsed = tumblrPostsFromApiJson({
      'response': {
        'posts': [
          {
            'blog_name': 'example',
            'id_string': '1',
            'type': 'photo',
            'photos': [
              {
                'original_size': {
                  'url': 'https://media.example/full.jpg',
                  'width': 1280,
                  'height': 960,
                },
                'alt_sizes': [
                  {'url': 'https://media.example/500.jpg', 'width': 500},
                  {'url': 'https://media.example/250.jpg', 'width': 250},
                  {'url': 'https://media.example/75.jpg', 'width': 75},
                ],
              },
            ],
          },
          {
            'blog_name': 'example',
            'id_string': '2',
            'content': [
              {'type': 'image', 'media': media},
            ],
          },
          {
            'blog_name': 'example',
            'id_string': '3',
            'content': [
              {'type': 'link', 'title': 'enlace', 'poster': media},
            ],
          },
        ],
        '_links': {
          'next': {'href': '/v2/user/dashboard?offset=20'},
        },
      },
    });
    expect(parsed.posts[0].preview, 'https://media.example/500.jpg');
    expect(parsed.posts[0].sample, 'https://media.example/500.jpg');
    expect(parsed.posts[0].file, 'https://media.example/full.jpg');
    expect(parsed.posts[1].preview, 'https://media.example/540.jpg');
    expect(parsed.posts[1].file, 'https://media.example/1280.jpg');
    expect(parsed.posts[2].preview, 'https://media.example/540.jpg');
    expect(parsed.nextHref, '/v2/user/dashboard?offset=20');
  });

  test('§1326 OAuth offset routes paginate without cursor', () {
    for (final String path in [
      'timeline/dashboard',
      'user/likes',
      'blog/example/posts',
    ]) {
      expect(
        tumblrOAuthOffsetPaginated((path: path, query: const {})),
        isTrue,
        reason: path,
      );
    }
    // Tagged is cursor-paginated, internal routes website-only.
    expect(
      tumblrOAuthOffsetPaginated((
        path: 'timeline/search',
        query: const {'query': 'beastars'},
      )),
      isFalse,
    );
    expect(
      tumblrOAuthOffsetPaginated((path: 'explore/trending', query: const {})),
      isFalse,
    );
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('tumblrOAuthOffsetPaginated(route)'));
    expect(client, contains('nextHref: url'));
    // Page 2+ offset never replays page 1 as fallback.
    expect(client, contains('pageNumber > 1 && (oauthOffset || url != null)'));
  });
}
