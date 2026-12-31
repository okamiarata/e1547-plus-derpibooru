import 'dart:io';

import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1281 (Okami 2026-12-31): Linpx integrated §1218 but
// missing from the Fiction/Stories Fanfic sources picker.
void main() {
  test('shared search list includes Linpx in menu order', () {
    expect(fanficSearchSources, contains(linpxSource));
    // §1282 appended Pixiv/Inkbunny, §1283 Weasyl, after Linpx.
    expect(
      fanficSearchSources.elementAt(fanficSearchSources.length - 4),
      linpxSource,
    );
    expect(fanficSourceLabel(linpxSource), 'Linpx');
    // Link-import-only sources stay out of search.
    expect(fanficSearchSources, isNot(contains(wattpadSource)));
  });

  test('picker reads the shared list and names the host', () {
    final String widget = File(
      'lib/studio/widget/fanfics.dart',
    ).readAsStringSync();
    expect(widget, contains('...fanficSearchSources'));
    expect(widget, contains("linpxSource => 'linpx.ink'"));
  });
}
