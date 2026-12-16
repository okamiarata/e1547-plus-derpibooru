import 'package:e1547/shared/widget/media_kind_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§571 folder badge is bubble like Pools', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              SizedBox(width: 200, height: 200),
              Positioned(
                top: 4,
                right: 4,
                child: MediaKindBadge(kind: MediaKind.folder),
              ),
            ],
          ),
        ),
      ),
    );
    final Container bubble = tester.widget<Container>(
      find.descendant(
        of: find.byType(MediaKindBadge),
        matching: find.byType(Container),
      ),
    );
    final BoxDecoration decoration = bubble.decoration! as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);
    expect(decoration.color, Colors.black45);
    expect(find.byIcon(Icons.folder), findsOneWidget);
    // 18 icon + 6 padding each side, same as ElementTile.
    expect(tester.getSize(find.byType(MediaKindBadge)), const Size(30, 30));
  });

  testWidgets('§571 overlay badge inset from corner', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaKindOverlay(
            kind: MediaKind.folder,
            child: SizedBox(width: 200, height: 200),
          ),
        ),
      ),
    );
    final Positioned positioned = tester.widget<Positioned>(
      find.ancestor(
        of: find.byType(MediaKindBadge),
        matching: find.byType(Positioned),
      ),
    );
    expect(positioned.top, 4);
    expect(positioned.right, 4);
  });
}
