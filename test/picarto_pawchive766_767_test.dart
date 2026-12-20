import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §766/§767: Picarto/Pawchive/Itaku were missing from
/// the Gallery capture branch, so their proofs never
/// ran and the check stayed opaque signed in.
void main() {
  bool ready(String host, Map<String, String> cookies, String page) =>
      customHostCaptureSessionReady(
        cookies: cookies,
        pageHtml: page,
        pageUrl: 'https://$host/',
        host: host,
      );

  test('§767 Pawchive Logout visible lights, guest never', () {
    expect(
      ready('pawchive.pw', const {'session_id': 'x'},
          'Artists Posts Logout Log in'),
      isTrue,
    );
    expect(
      ready('pawchive.pw', const {'session_id': 'guest'},
          'Artists Log in Sign up'),
      isFalse,
    );
    expect(
      ready('pawchive.pw', const {'cookie_consent': 'yes'}, 'Logout'),
      isFalse,
    );
  });

  test('§767 Itaku signed-in lights, guest never', () {
    expect(
      ready('itaku.ee', const {'remember_web_x': 'y'},
          'Home Dashboard Messages Logout'),
      isTrue,
    );
    expect(
      ready('itaku.ee', const {'remember_web_x': 'guest'},
          'Home Log in Sign up'),
      isFalse,
    );
  });
  test('§768 PawPalz Create Story lights, guest never', () {
    expect(
      ready('pawpalz.us', const {'pp_session': 'x'},
          'Global Create Story Passkeys Accept cookies'),
      isTrue,
    );
    expect(
      ready('pawpalz.us', const {'pp_session': 'guest'},
          'Global Log in Sign up'),
      isFalse,
    );
  });
}
