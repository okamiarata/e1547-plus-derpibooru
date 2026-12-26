import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §984 (Okami 2026-12-24 16:26 CST): PawPalz feed
/// still served no posts with the saved session.
/// PawPalz was in neither the dart:io adapter list nor
/// the captured-agent list, so the manual session
/// cookie never reached its API (Philomena failure).
void main() {
  test('§984 api headers carry the saved session cookie', () {
    final Map<String, String> headers = pawpalzApiHeaders({
      'cookie': 'session=abc; XSRF-TOKEN=tok123',
    });
    expect(headers['Cookie'], 'session=abc; XSRF-TOKEN=tok123');
    expect(headers['x-xsrf-token'], 'tok123');
    expect(pawpalzSessionHasCookie({'Cookie': 'session=abc'}), isTrue);
    expect(pawpalzSessionHasCookie(const {}), isFalse);
    expect(pawpalzApiHeaders(const {}), isNot(contains('Cookie')));
  });

  test('§984 pawpalz reads over dart:io with captured agent', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    // Captured browser agent branch.
    expect(
      dio,
      contains(
        'isPawpalzHost(identity.host) ||\n                  isCustomHostWebsiteSessionHost',
      ),
    );
    // dart:io adapter branch (manual Cookie verbatim).
    // §1021: later branches (§1007/§1016) joined the
    // same if after PawPalz, so the closing shape moved.
    expect(dio, contains('isPawpalzHost(identity.host) ||'));
    expect(dio, contains('dio.httpClientAdapter = IOHttpClientAdapter();'));
  });

  test('§984 feed json still parses to cards', () {
    final List<Post> posts = pawpalzPostsFromFeedJson([
      {
        'id': 1,
        'like_type_id': 'photo',
        'like_item_id': 9,
        'status': 'hola',
        'user': {'id': 2, 'user_name': 'someone'},
        'embed_object': {
          'image': {'origin': 'https://www.pawpalz.us/storage/a.jpg'},
        },
      },
    ]);
    expect(posts.single.preview, contains('a.jpg'));
  });
}
