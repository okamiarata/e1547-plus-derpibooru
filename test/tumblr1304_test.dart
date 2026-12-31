import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1304 official routes only where the API really has them', () {
    expect(
      tumblrOAuthApiRoute((
        path: 'timeline/dashboard',
        query: const {},
      ), page: 1)?.path,
      'user/dashboard',
    );
    final page2 = tumblrOAuthApiRoute((
      path: 'timeline/dashboard',
      query: const {},
    ), page: 2);
    expect(page2?.query['offset'], '20');
    expect(
      tumblrOAuthApiRoute((path: 'user/likes', query: const {}), page: 1)?.path,
      'user/likes',
    );
    expect(
      tumblrOAuthApiRoute((
        path: 'blog/example/posts',
        query: const {},
      ), page: 1)?.path,
      'blog/example/posts',
    );
    expect(
      tumblrOAuthApiRoute((
        path: 'timeline/search',
        query: const {'query': 'beastars'},
      ), page: 1)?.path,
      'tagged',
    );
    // Internal-only routes stay on the website legs.
    for (final String path in [
      'tabs/for_you',
      'timeline/hubs',
      'explore/trending',
      'explore/posts/photos',
    ]) {
      expect(
        tumblrOAuthApiRoute((path: path, query: const {}), page: 1),
        isNull,
        reason: path,
      );
    }
  });

  test('§1304 official legacy shape parses (dashboard + liked_posts)', () {
    final parsed = tumblrPostsFromApiJson({
      'meta': {'status': 200},
      'response': {
        'posts': [
          {
            'blog_name': 'example',
            'id': 123,
            'id_string': '123',
            'post_url': 'https://example.tumblr.com/post/123',
            'type': 'photo',
            'timestamp': 1700000000,
            'tags': ['beastars'],
            'reblog_key': 'rk-test',
            'note_count': 7,
            'liked': true,
            'photos': [
              {
                'original_size': {
                  'url': 'https://media.example/full.jpg',
                  'width': 1280,
                  'height': 960,
                },
                'alt_sizes': [
                  {'url': 'https://media.example/small.jpg', 'width': 250},
                ],
              },
            ],
            'caption': '<p>hola</p>',
          },
        ],
      },
    });
    expect(parsed.posts, hasLength(1));
    expect(parsed.posts.single.uploaderName, 'example');
    expect(parsed.posts.single.file, 'https://media.example/full.jpg');
    expect(parsed.posts.single.isFavorited, isTrue);
    expect(
      tumblrLikeTargetForPost(parsed.posts.single.id)?.reblogKey,
      'rk-test',
    );

    final likes = tumblrPostsFromApiJson({
      'response': {
        'liked_posts': [
          {
            'blog_name': 'example',
            'id_string': '456',
            'type': 'text',
            'title': 'titulo',
            'body': '<p>texto</p>',
          },
        ],
      },
    });
    expect(likes.posts, hasLength(1));
    expect(likes.posts.single.description, contains('texto'));
  });

  test('§1304 client wires OAuth leg first, no keys logged', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('_tumblrOAuthFeed'));
    expect(client, contains('https://api.tumblr.com/v2/'));
    expect(client, contains('leg=oauth'));
    expect(client, contains('hasTumblrOAuth(identity.headers)'));
    // Bearer only on the official leg; never log values.
    for (final String line in client.split('\n')) {
      if (line.contains('Logger') || line.contains('TumblrFeed leg')) {
        expect(line, isNot(contains('accessToken')));
        expect(line, isNot(contains('consumerKey')));
        expect(line, isNot(contains('secretKey')));
      }
    }
  });
}
