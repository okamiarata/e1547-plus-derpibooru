import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §771 Twitch website session + §772 categories.
void main() {
  bool ready(Map<String, String> cookies, String page) =>
      customHostCaptureSessionReady(
        cookies: cookies,
        pageHtml: page,
        pageUrl: 'https://www.twitch.tv/directory/all',
        host: 'twitch.tv',
      );

  test('§771 auth-token + login lights, guest never', () {
    expect(
      ready(const {'auth-token': 'x', 'login': 'user'}, 'Following Browse'),
      isTrue,
    );
    expect(
      ready(const {'unique_id': 'g', 'server_session_id': 'g'},
          'Log In Sign Up'),
      isFalse,
    );
    expect(ready(const {'auth-token': 'x'}, 'Following'), isFalse);
  });
}
