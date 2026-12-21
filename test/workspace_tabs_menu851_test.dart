import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§851 every tab, primary included, has right-click options', () {
    final String tabs = File(
      'lib/app/widget/workspace_tabs.dart',
    ).readAsStringSync();
    expect(tabs, contains('_showTabMenu('));
    expect(tabs, isNot(contains('onSecondaryTapDown: spec == null')));
    expect(tabs, contains("'Open in independent window'"));
    expect(tabs, contains("'Duplicate tab'"));
    // Primary detach is a copy: index -1 never closes it.
    expect(tabs, contains('spec == null ? -1 : tabIndex - 1'));
    // Extra tabs keep split + close.
    expect(tabs, contains("'Move to split view'"));
    expect(tabs, contains("'Close tab'"));
  });
}
