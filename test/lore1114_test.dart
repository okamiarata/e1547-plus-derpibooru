import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1114 Lore/Wiki full width, responsive columns', () {
    final String lore =
        File('lib/studio/widget/lore.dart').readAsStringSync();
    // §1114: the Lore/Wiki list page fills the content
    // width like Stories/Fanfics (§1113), never the
    // 600px column.
    expect(lore, contains('maxWidth: double.infinity'));
    // Entries keep the shared wiki Card (like, "+",
    // folder options) in the shared responsive
    // delegate at the Card's fixed height, never one
    // stretched full-width column.
    expect('homeGridDelegate('.allMatches(lore).length, 1);
    expect(lore, contains('mainAxisExtent: 188'));
    expect(lore, contains('_loreTile(entries[index])'));
  });
}
