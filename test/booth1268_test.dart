import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1268 sign_in href alone never vetoes signed BOOTH page', () {
    expect(
      boothPageSignedIn(
        'https://accounts.booth.pm/sign_in '
        'https://accounts.booth.pm/wish_lists Sign out',
      ),
      isTrue,
    );
    // Guest nav label still vetoes (§1259 PC capture).
    expect(
      boothPageSignedIn('Sign In https://accounts.booth.pm/wish_lists'),
      isFalse,
    );
    expect(
      pixivFamilyServiceCaptureReady(
        service: 'booth',
        cookies: const {'_plaza_session_nktz7u': 'signed'},
        pageHtml:
            'https://accounts.booth.pm/sign_in '
            'https://accounts.booth.pm/wish_lists',
        pageUrl: boothHomeUrl,
      ),
      isTrue,
    );
  });

  test('§1268 wish list hidden script is HAR XHR shape', () {
    final String script = boothWishListHiddenScript(2);
    expect(script, contains('/wish_list_name_items.json?page=2'));
    expect(script, contains('X-CSRF-Token'));
    expect(script, contains('XMLHttpRequest'));
    // §1277: no guest early-exit skipping the reference
    // document leg; signed proof rides the envelope.
    expect(script, contains('signed:signed'));
    expect(script, isNot(contains("outcome:'guest'")));
  });

  test('§1268 wish script reports guest nav honestly', () {
    final String script = boothWishHiddenScript(7);
    expect(script, contains("outcome:'guest'"));
    expect(script, contains('/items/7/wish_list'));
  });
}
