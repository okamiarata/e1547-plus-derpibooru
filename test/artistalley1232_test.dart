import 'dart:io';

import 'package:e1547/post/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1232 missing cursor rebuilds only Artist Alley browse', () {
    expect(
      artistAlleyMissingCursorRebuilds(
        isArtistAlley: true,
        planUrl: 'https://artistalley.org/browse?sort=newest',
        artist: null,
      ),
      isTrue,
    );
    expect(
      artistAlleyMissingCursorRebuilds(
        isArtistAlley: true,
        planUrl: 'https://artistalley.org/@someone',
        artist: 'someone',
      ),
      isFalse,
    );
    expect(
      artistAlleyMissingCursorRebuilds(
        isArtistAlley: false,
        planUrl: 'https://example.com/browse',
        artist: null,
      ),
      isFalse,
    );
  });

  test('§1232 client falls through to rebuild, tail logged', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('artistAlleyMissingCursorRebuilds('));
    expect(client, contains('ArtistAlley leg=tail'));
  });
}
