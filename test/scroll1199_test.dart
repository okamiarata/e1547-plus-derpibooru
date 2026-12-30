import 'package:e1547/shared/data/hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1199 commissions.gg Or still cut', () {
    test('no early return before scanning inner containers', () {
      final int scan = captureScrollUnlockScript.indexOf("querySelectorAll('body *')");
      final int pageScrolls = captureScrollUnlockScript.indexOf("'page-scrolls'");
      expect(scan, greaterThan(-1));
      // page-scrolls is only the nothing-unlocked outcome,
      // after the inner-container scan (§1184 returned early).
      expect(pageScrolls, greaterThan(scan));
    });

    test('descendant rect and viewport-height growth', () {
      expect(captureScrollUnlockScript, contains('getBoundingClientRect'));
      expect(captureScrollUnlockScript, contains("'height', 'auto'"));
      expect(captureScrollUnlockScript, contains('vh * 0.9'));
      expect(captureScrollUnlockScript, contains('clientHeight < 200'));
    });
  });
}
