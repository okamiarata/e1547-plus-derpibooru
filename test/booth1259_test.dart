import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1259 BOOTH guest plaza cookie never lights Confirm', () {
    expect(
      pixivFamilyServiceCaptureReady(
        service: 'booth',
        cookies: const {'_plaza_session_nktz7u': 'guest'},
        pageHtml: 'BOOTH Search Sign In About BOOTH Create Shop',
        pageUrl: boothHomeUrl,
      ),
      isFalse,
    );
    expect(boothPageSignedIn('Sign In https://accounts.booth.pm/wish_lists'),
        isFalse);
    expect(
      pixivFamilyServiceCaptureReady(
        service: 'booth',
        cookies: const {'_plaza_session_nktz7u': 'signed'},
        pageHtml: 'https://accounts.booth.pm/wish_lists Sign out',
        pageUrl: boothHomeUrl,
      ),
      isTrue,
    );
  });

  test('§1259 wish script carries UJS XHR shape and status', () {
    final String script = boothWishHiddenScript(7);
    expect(script, contains('X-Requested-With'));
    expect(script, contains('XMLHttpRequest'));
    final failed = boothWishHiddenOutcome(
      '{"outcome":"failed","status":422,"count":0,"wished":false}',
    );
    expect(failed.status, 422);
    expect(failed.wished, isFalse);
  });
}
