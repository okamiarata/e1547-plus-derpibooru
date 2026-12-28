import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1145 BOOTH 403 on PC', () {
    const String error =
        'BOOTH needs your sign-in for this (HTTP 403). '
        'Your saved BOOTH website session was not deleted; '
        'reconnect it (its own link in Edit account), then '
        'try again.';

    test('readable BOOTH error survives friendly rewrite', () {
      expect(friendlySourceError(error), error);
      expect(sessionErrorNeedsSignIn(error), isTrue);
    });

    test('exception carries status for hidden/guest retry', () {
      const BoothException e = BoothException(error, statusCode: 403);
      expect(e.statusCode, 403);
      expect(e.toString(), error);
    });

    test('hidden document parses listing, login proves nothing', () {
      const String listing =
          '<ul><li class="item-card" data-product-id="123">'
          ' <a href="https://booth.pm/en/items/123">'
          ' <span class="item-card__title"><a>Item</a></span>'
          ' </a></li></ul>';
      expect(boothPostsFromHtml(listing).single.id, 123);
      expect(boothPostsFromHtml('<html><body>Log in</body></html>'), isEmpty);
    });

    test('hidden leg refuses non-BOOTH hosts', () async {
      expect(await boothHiddenDocument('https://www.pixiv.net/'), isNull);
    });
  });
}
