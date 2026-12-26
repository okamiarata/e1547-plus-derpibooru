import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// §1055 (Okami, 2026-12-25 22:00 CST): «A veces sale ese
// error al intentar abrir las opciones» — the tile-anchored
// PopupMenuButton sometimes died with "Bad state: RenderBox
// was not laid out: RenderFractionalTranslation" and the
// whole grid body became the error card (same death as
// Downloads §533). Post options are a bottom sheet now:
// no tile anchor to lose.
void main() {
  testWidgets('§1055 sheet paints entries + divider, tap runs action', (
    tester,
  ) async {
    final List<String> ran = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.more_vert),
              onPressed: () => showPopupEntriesSheet(context, [
                PopupMenuTile(
                  value: () => ran.add('share'),
                  title: 'Share',
                  icon: Icons.share,
                ),
                const PopupMenuDivider(),
                PopupMenuTile(
                  value: () => ran.add('copy'),
                  title: 'Copy URL',
                  icon: Icons.link,
                ),
              ]),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Copy URL'), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
    await tester.tap(find.text('Copy URL'));
    await tester.pumpAndSettle();
    expect(ran, ['copy']);
    expect(find.text('Share'), findsNothing);
  });

  test('§1055 grid/feed/detail/fullscreen use the sheet, no anchor', () {
    final String tile = File(
      'lib/post/widget/search/widget/tile.dart',
    ).readAsStringSync();
    final String detail = File(
      'lib/post/widget/detail/appbar.dart',
    ).readAsStringSync();
    final String fullscreen = File(
      'lib/post/widget/fullscreen/appbar.dart',
    ).readAsStringSync();
    expect(tile, contains('showPostOptionsSheet(context, post)'));
    expect(tile, contains('showPopupEntriesSheet(context, ['));
    expect(detail, contains('showPostOptionsSheet(context, post)'));
    expect(fullscreen, contains('userActions: false'));
    for (final String source in [tile, detail, fullscreen]) {
      expect(source, isNot(contains('PopupMenuButton')));
    }
  });
}
