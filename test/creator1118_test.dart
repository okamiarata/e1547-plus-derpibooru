import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1118 Creator Home full width, shared responsive grids', () {
    final String creator =
        File('lib/studio/widget/creator_home.dart').readAsStringSync();
    // §1112/§1118: never the 600px column.
    expect(creator, contains('maxWidth: double.infinity'));
    expect(creator, contains('§1118'));
    // Both recent grids use Fiction Home's shared delegate,
    // not Creator's own column formula.
    expect('homeGridDelegate(context, constraints.maxWidth)'
        .allMatches(creator)
        .length, 2);
    expect(creator, isNot(contains('crossAxisCount: crossAxisCount')));
    expect(creator, isNot(contains('(constraints.maxWidth / tileSize)')));
    // At a glance + activity stay in the full-width ListView.
    expect(creator, contains('HomeCountGrid('));
    expect(creator, contains('StudioActivityTile(entry: entry)'));
  });
}
