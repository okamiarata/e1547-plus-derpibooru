import 'dart:io';

import 'package:e1547/post/data/deviantart.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1369 (Okami, 2027-01-01 10:29 CST, Android build
/// §1344–§1351): DeviantArt browse popular/newest/
/// userjournals 404, gallery/all limit=50 answered 400,
/// and a TextSpan "string is not well-formed UTF-16"
/// error. Browse routes are retired upstream (Home
/// already falls back to RSS) but were re-asked every
/// page; the official list cap is limit 24; DA text can
/// carry a lone surrogate.
void main() {
  setUpAll(initializeTestApp);

  test('§1369 lone surrogates replaced, valid emoji kept', () {
    expect(deviantArtWellFormed('a\uD83D b'), 'a\uFFFD b');
    expect(deviantArtWellFormed('a\uDE00b'), 'a\uFFFD b'.replaceAll(' ', ''));
    expect(deviantArtWellFormed('ok \u{1F600}'), 'ok \u{1F600}');
    expect(deviantArtWellFormed('plain'), 'plain');
  });

  test('§1369 limit cap 24 and gone browse remembered', () {
    final String oauth = File(
      'lib/shared/data/deviantart_oauth.dart',
    ).readAsStringSync();
    expect(oauth, contains('limit > 24 ? 24 : limit'));
    expect(oauth, contains('_goneBrowseRoutes'));
    expect(oauth, contains("'browse/userjournals'"));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('value > 24 ? 24 : value'));
  });
}
