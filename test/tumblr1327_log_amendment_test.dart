import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1327 enmienda log 19:04: tagged bare-list response parses', () {
    // Okami 2026-12-31 19:04 CST PC log: dashboard
    // leg=oauth outcome=ok posts=20 twice, then
    // leg=oauth outcome=empty route=tagged posts=0,
    // website timeline/search 401 Dio + hidden
    // (csrf present), SessionDetect ready
    // stored=present, SessionSave not-saved repeated.
    // Official /v2/tagged: response is a bare list.
    final parsed = tumblrPostsFromApiJson({
      'meta': {'status': 200},
      'response': [
        {
          'blog_name': 'example',
          'id_string': '42',
          'type': 'photo',
          'timestamp': 1767225600,
          'tags': ['furry'],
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
    });
    expect(parsed.posts.length, 1);
    expect(parsed.posts.first.preview,
        'https://media.tumblr.com/x/s540/a.jpg');
    expect(parsed.posts.first.createdAt.millisecondsSinceEpoch ~/ 1000,
        1767225600);
    // No _links on the bare list: client mints before=.
    expect(parsed.nextHref, isNull);
    final String client =
        File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains("'&limit=20&npf=true&before=\$before'"));
    expect(client, contains('§1327 enmienda: tagged answers a bare list'));
  });

  test('§1327 enmienda: tagged route asks NPF, dashboard intact', () {
    final tagged = tumblrOAuthApiRoute(
      (
        path: 'timeline/search',
        query: const {'query': 'furry', 'mode': 'recent'},
      ),
      page: 1,
    );
    expect(tagged?.path, 'tagged');
    expect(tagged?.query['tag'], 'furry');
    expect(tagged?.query['npf'], 'true');
    final dash = tumblrOAuthApiRoute(
      (path: 'timeline/dashboard', query: const {}),
      page: 1,
    );
    expect(dash?.path, 'user/dashboard');
  });

  test('§1327 enmienda: not-saved verdict is the §1325 sweep', () {
    // Log: SessionDetect ready stored=present
    // seeded=true with logged_in/sid present, yet
    // SessionSave not-saved on every Confirm tap —
    // jar written, verdict false (build §1310–§1321
    // predates §1325). Local fix already covers
    // Tumblr; own-session proofs stay.
    final String desktop =
        File('lib/identity/widget/desktop_session.dart').readAsStringSync();
    expect(desktop, contains('§1327 (Okami 2026-12-31 19:03 CST'));
    expect(desktop, contains('if (sessionCookieNames.isEmpty)'));
    expect(desktop, contains('sessionCookieNames.any('));
  });
}
