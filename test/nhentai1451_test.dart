import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1451 nhentai capture never seeds stored dead pair', () {
    expect(captureSeedsStoredSession('nhentai.net'), isFalse);
    expect(captureSeedsStoredSession('https://www.nhentai.net'), isFalse);
    expect(captureSeedsStoredSession('myhentaigallery.com'), isTrue);
    expect(
      nhentaiCaptureClearCookieNames,
      containsAll(['access_token', 'refresh_token']),
    );
    expect(nhentaiCaptureClearCookieNames, isNot(contains('age_verified')));
  });
}
