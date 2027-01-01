import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1326 enmienda log 19:02: OAuth ok 20 posts, página 2 por offset', () {
    // Okami 2026-12-31 19:02 CST PC log: leg=oauth
    // outcome=ok route=user/dashboard page=1 posts=20
    // attempt=0, summary leg=oauth route=
    // timeline/dashboard posts=20 cookie=present
    // seeded=25. Session/OAuth are proven; «incompleto»
    // is pagination: page 2+ must ride the official
    // API offset, never wait for a website cursor.
    const route = (path: 'timeline/dashboard', query: <String, String>{});
    final api = tumblrOAuthApiRoute(route, page: 2);
    expect(api?.path, 'user/dashboard');
    expect(api?.query['offset'], '20');
    expect(api?.query['limit'], '20');
    expect(tumblrOAuthOffsetPaginated(route), isTrue);
    final page3 = tumblrOAuthApiRoute(route, page: 3);
    expect(page3?.query['offset'], '40');
  });

  test('§1326 enmienda: preview nunca la rendición más chica', () {
    // Captura 19:01: thumbnails de muy baja calidad.
    // NPF media / alt_sizes carry 75–100px tiers last;
    // preview takes smallest >=500px, else largest.
    final String? url = tumblrPreviewUrlFromMedia([
      {'url': 'https://media.tumblr.com/x/s1280/a.jpg', 'width': 1280},
      {'url': 'https://media.tumblr.com/x/s540/a.jpg', 'width': 540},
      {'url': 'https://media.tumblr.com/x/s100/a.jpg', 'width': 100},
      {'url': 'https://media.tumblr.com/x/s75/a.jpg', 'width': 75},
    ]);
    expect(url, 'https://media.tumblr.com/x/s540/a.jpg');
    final String? smallOnly = tumblrPreviewUrlFromMedia([
      {'url': 'https://media.tumblr.com/x/s250/a.jpg', 'width': 250},
      {'url': 'https://media.tumblr.com/x/s75/a.jpg', 'width': 75},
    ]);
    expect(smallOnly, 'https://media.tumblr.com/x/s250/a.jpg');
  });

  test('§1326 enmienda: parser lee _links.next oficial', () {
    final parsed = tumblrPostsFromApiJson({
      'meta': {'status': 200},
      'response': {
        'posts': [
          {
            'blog_name': 'skunkes',
            'id_string': '123',
            'type': 'photo',
            'photos': [
              {
                'original_size': {
                  'url': 'https://media.tumblr.com/x/s1280/a.jpg',
                  'width': 1280,
                  'height': 960,
                },
                'alt_sizes': [
                  {
                    'url': 'https://media.tumblr.com/x/s540/a.jpg',
                    'width': 540,
                    'height': 405,
                  },
                  {
                    'url': 'https://media.tumblr.com/x/s75/a.jpg',
                    'width': 75,
                    'height': 56,
                  },
                ],
              },
            ],
          },
        ],
        '_links': {
          'next': {'href': '/v2/user/dashboard?offset=20'},
        },
      },
    });
    expect(parsed.posts.length, 1);
    expect(parsed.posts.first.preview,
        'https://media.tumblr.com/x/s540/a.jpg');
    expect(parsed.posts.first.file,
        'https://media.tumblr.com/x/s1280/a.jpg');
    expect(parsed.nextHref, '/v2/user/dashboard?offset=20');
  });
}
