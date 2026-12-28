import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1138 Pixiv FANBOX/BOOTH options on PC', () {
    test('family shortcuts navigate between own pages', () {
      expect(
        captureHostNavigationAllowed(
          'www.pixiv.net',
          Uri.parse(fanboxHomeUrl),
        ),
        isTrue,
      );
      expect(
        captureHostNavigationAllowed('www.pixiv.net', Uri.parse(boothHomeUrl)),
        isTrue,
      );
      expect(
        captureHostNavigationAllowed('www.fanbox.cc', Uri.parse(boothHomeUrl)),
        isTrue,
      );
      expect(
        captureHostNavigationAllowed('booth.pm', Uri.parse(pixivLoginUrl)),
        isTrue,
      );
    });

    test('ad/popup hosts stay refused in Pixiv capture', () {
      expect(
        captureHostNavigationAllowed(
          'www.pixiv.net',
          Uri.parse('https://best.aliexpress.com/'),
        ),
        isFalse,
      );
    });

    test('FANBOX guest cookie alone never lights Confirm', () {
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'fanbox',
          cookies: const {'FANBOXSESSID': 'guest'},
          pageHtml: '<html>guest</html>',
          pageUrl: fanboxHomeUrl,
        ),
        isFalse,
      );
      // A Pixiv session alone never proves BOOTH.
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'booth',
          cookies: const {'PHPSESSID': '123_abc'},
          pageHtml: '<html>signed</html>',
          pageUrl: boothHomeUrl,
        ),
        isFalse,
      );
    });
  });
}
