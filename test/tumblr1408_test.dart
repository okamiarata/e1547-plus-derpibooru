import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1408 OAuth like form carries numeric id + reblog_key', () {
    final form = tumblrOAuthLikeForm((
      id: '123456789',
      reblogKey: 'rk-test',
      blog: 'blog-test',
      placementId: '',
    ));
    expect(form['id'], 123456789);
    expect(form['reblog_key'], 'rk-test');
    expect(
      tumblrOAuthLikeConfirmed(200, {
        'meta': {'status': 200},
      }),
      isTrue,
    );
    expect(
      tumblrOAuthLikeConfirmed(401, {
        'meta': {'status': 401},
      }),
      isFalse,
    );
    expect(tumblrOAuthLikeConfirmed(200, 'nope'), isFalse);
  });

  test('§1408 like leg form-encoded, 401 refresh retry, named', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('data: tumblrOAuthLikeForm(target)'));
    expect(client, contains('Headers.formUrlEncodedContentType'));
    expect(client, contains('forceRefresh: attempt > 0'));
    expect(client, contains('leg=oauth outcome=no-target'));
    expect(client, contains(r"write=${oauth.scopes.contains('write')}"));
    // No website session: honest OAuth error, no hidden burn.
    expect(client, contains('oauthAttempted && !hasCustomHostSession'));
  });
}
