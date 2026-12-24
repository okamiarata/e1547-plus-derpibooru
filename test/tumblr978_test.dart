import 'package:e1547/post/data/tumblr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§978 routes: dashboard, hot, types, likes, blog, search', () {
    expect(tumblrApiRouteForTags('')!.path, 'timeline/dashboard');
    expect(tumblrApiRouteForTags('order:score')!.path, 'explore/trending');
    expect(tumblrApiRouteForTags('type:image')!.path, 'explore/posts/photos');
    expect(tumblrApiRouteForTags('type:video')!.path, 'explore/posts/video');
    expect(tumblrApiRouteForTags('fav:me')!.path, 'user/likes');
    expect(tumblrApiRouteForTags('user:someblog')!.path, 'blog/someblog/posts');
    final search = tumblrApiRouteForTags('furry art')!;
    expect(search.path, 'timeline/search');
    expect(search.query['query'], 'furry art');
    expect(search.query['mode'], 'recent');
    expect(tumblrApiRouteForTags('furry order:score')!.query['mode'], 'top');
  });

  test('§978 NPF post parses media, like state and target', () {
    final parsed = tumblrPostsFromApiJson({
      'response': {
        'timeline': {
          'elements': [
            {'objectType': 'client_side_ad_waterfall'},
            {
              'objectType': 'post',
              'idString': '123',
              'blogName': 'someblog',
              'postUrl': 'https://www.tumblr.com/someblog/123',
              'timestamp': 1700000000,
              'tags': ['furry art'],
              'liked': true,
              'likeCount': 7,
              'noteCount': 9,
              'reblogKey': 'rk',
              'placementId': 'pl',
              'content': [
                {'type': 'text', 'text': 'hola'},
                {
                  'type': 'image',
                  'media': [
                    {
                      'url': 'https://64.media.tumblr.com/a/s100/x.jpg',
                      'width': 100,
                      'height': 100,
                      'type': 'image/jpeg',
                    },
                    {
                      'url': 'https://64.media.tumblr.com/a/s1280/x.jpg',
                      'width': 1280,
                      'height': 960,
                      'type': 'image/jpeg',
                    },
                  ],
                },
              ],
            },
          ],
          'links': {
            'next': {'href': '/api/v2/timeline/dashboard?cursor=abc'},
          },
        },
      },
    });
    expect(parsed.posts, hasLength(1));
    final post = parsed.posts.single;
    expect(post.file, contains('s1280'));
    expect(post.isFavorited, isTrue);
    expect(post.uploaderName, 'someblog');
    expect(post.description, contains('hola'));
    expect(parsed.nextHref, contains('cursor=abc'));
    expect(tumblrLikeTargetForPost(post.id)!.reblogKey, 'rk');
  });

  test('§978 csrf token from dashboard page', () {
    expect(tumblrCsrfTokenFromHtml('{"csrfToken":"tok123"}'), 'tok123');
    expect(tumblrCsrfTokenFromHtml('<html>guest</html>'), isNull);
  });
}
