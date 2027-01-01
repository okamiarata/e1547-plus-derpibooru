import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1400 signed marker tells signed csrf from guest csrf', () {
    // Saved jar carries Tumblr's own marker (§976).
    expect(tumblrDashboardSigned(sessionCookie: 'sid=x; logged_in=1'), isTrue);
    // Guest jar: logged_in=0/absent, guest prompt page.
    expect(
      tumblrDashboardSigned(
        sessionCookie: 'sid=x; logged_in=0',
        html: '<a>Log in</a><a>Sign up</a>{"csrfToken":"guest"}',
      ),
      isFalse,
    );
    expect(tumblrDashboardSigned(sessionCookie: 'sid=x'), isFalse);
    // Signed page text without the readable cookie.
    expect(
      tumblrDashboardSigned(
        sessionCookie: 'sid=x',
        html: '<a href="/dashboard">Home</a><button>Log out</button>',
      ),
      isTrue,
    );
    // Guest prompt vetoes stray logout text (§976).
    expect(tumblrDashboardSigned(html: 'Log in Sign up Log out'), isFalse);
  });

  test('§1400 hidden budget named, guest retry and fetcher cut', () {
    expect(tumblrHiddenRunnerTimeout, const Duration(seconds: 60));
    expect(tumblrHiddenCallerTimeout, greaterThan(tumblrHiddenRunnerTimeout));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('timeout: tumblrHiddenRunnerTimeout'));
    expect(client, contains('.timeout(tumblrHiddenCallerTimeout)'));
    expect(client, contains(r'signed=$_tumblrCsrfSigned'));
    expect(client, contains('!_tumblrCsrfSigned'));
    // OAuth no-session is named, never silent.
    expect(client, contains('leg=oauth outcome=no-session'));
    expect(client, contains('refreshDead='));
    // Generic fetcher (no x-csrf) only runner-less.
    expect(client, contains('!runnerAnswered && runner == null'));
  });
}
