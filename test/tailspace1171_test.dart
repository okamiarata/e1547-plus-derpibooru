import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1171 Tailspace sesión PC 404', () {
    test('listing routes take the hidden leg, detail does not', () {
      expect(tailspaceListingPath('/'), isTrue);
      expect(tailspaceListingPath('/browse'), isTrue);
      expect(tailspaceListingPath('/browse-posts'), isTrue);
      expect(tailspaceListingPath('/artist/someone'), isTrue);
      expect(tailspaceListingPath('/user/someone/liked/comics'), isTrue);
      expect(tailspaceListingPath('/c/Some%20Comic'), isFalse);
      expect(tailspaceListingPath('/artist/someone/post/123'), isFalse);
    });
    test('walled 404 error names session, not missing comic', () {
      final String error = tailspaceWalledError(404, signedIn: true);
      expect(error, contains('HTTP 404'));
      expect(error, contains('was not deleted'));
      expect(error, isNot(contains('could not find')));
    });
  });
}
