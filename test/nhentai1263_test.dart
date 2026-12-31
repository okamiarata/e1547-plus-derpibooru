import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1263 favorites retry keeps XHR options, Dio leg bounded', () {
    final source = File('lib/post/data/nhentai.dart').readAsStringSync();
    expect(source, contains('options: options,'));
    expect(source, contains('nhentaiFavoritesOptions(cookie)'));
    expect(source, contains('.timeout(const Duration(seconds: 20))'));
    // Hidden seeded leg stays the fallback, session never deleted.
    expect(source, contains("outcome=favorites"));
    // §1263 amendment: favourites page is /user/favorites
    // (Okami 2026-12-30 19:50 CST), never /favorites/.
    expect(source, contains("nhentaiFavoritesPagePath = '/user/favorites'"));
    expect(source, isNot(contains("'/favorites/'")));
    expect(source, contains('/api/v2/favorites'));
  });
}
