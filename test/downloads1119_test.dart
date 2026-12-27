import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1119 downloaded copy opens offline, never refetches detail', () {
    final String references =
        File('lib/studio/widget/references.dart').readAsStringSync();
    final String downloads =
        File('lib/studio/widget/task5.dart').readAsStringSync();
    // Downloads marks its rebuilt copy (§1119).
    expect(downloads, contains('downloadedCopy: true'));
    expect(references, contains('bool downloadedCopy = false'));
    // The partial-detail gate is skipped for it, so a
    // cold registry (Hanimu synthetic id) can no longer
    // answer «not loaded yet» instead of painting the
    // downloaded file + recorded metadata offline.
    expect(references, contains('!downloadedCopy &&'));
    expect(
      references.indexOf('!downloadedCopy &&'),
      lessThan(references.indexOf('pushPostLoadingPage(context, post.id')),
    );
    // Normal resolved posts still fetch partial detail.
    expect(references, contains('postNeedsDetailFetch(client, post)'));
  });
}
