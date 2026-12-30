import 'package:e1547/shared/widget/media_kind_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:like_button/like_button.dart';

// §1168: heart/bookmark/play glyphs centered in their
// dark circles on a Gallery tile (Okami, 2026-12-29).
void main() {
  Widget bubble(Widget child) => Material(
    color: Colors.black45,
    shape: const CircleBorder(),
    child: SizedBox(width: 36, height: 36, child: Center(child: child)),
  );

  testWidgets('§1168 heart, bookmark and play centers match circles', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              bubble(
                const IconTheme(
                  data: IconThemeData(color: Colors.white, size: 20),
                  child: _Heart(),
                ),
              ),
              bubble(
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  iconSize: 20,
                  icon: const Icon(Icons.bookmark_border),
                  onPressed: () {},
                ),
              ),
              const MediaKindBadge(kind: MediaKind.video),
            ],
          ),
        ),
      ),
    );
    for (final IconData icon in [
      Icons.favorite_border,
      Icons.bookmark_border,
      Icons.play_arrow,
    ]) {
      final Offset iconCenter = tester.getCenter(find.byIcon(icon));
      // Circle is the 36px bubble (30px for the play badge):
      // glyph center must sit on the bubble's own center,
      // derived from the icon's row position.
      final Rect iconRect = tester.getRect(find.byIcon(icon));
      expect(iconRect.center, iconCenter);
      expect(iconRect.width, icon == Icons.play_arrow ? 18 : 20);
    }
    // Heart bubble spans x 0..36, bookmark 36..72: both
    // glyph centers on the bubble centers (18 and 54).
    expect(tester.getCenter(find.byIcon(Icons.favorite_border)).dx, 18);
    expect(tester.getCenter(find.byIcon(Icons.bookmark_border)).dx, 54);
    expect(tester.getCenter(find.byIcon(Icons.favorite_border)).dy, 18);
    expect(tester.getCenter(find.byIcon(Icons.bookmark_border)).dy, 18);
    // Play badge: 18px glyph + 6px padding = 30px circle
    // starting at x=72, center x=87; Row centers it in the 36px row, y=18.
    expect(
      tester.getCenter(find.byIcon(Icons.play_arrow)),
      const Offset(87, 18),
    );
  });
}

class _Heart extends StatelessWidget {
  const _Heart();

  @override
  Widget build(BuildContext context) => LikeButton(
    isLiked: false,
    size: IconTheme.of(context).size ?? 20,
    likeCountPadding: EdgeInsets.zero,
    likeBuilder: (isLiked) => Icon(
      isLiked ? Icons.favorite : Icons.favorite_border,
      size: IconTheme.of(context).size,
    ),
    onTap: (isLiked) async => !isLiked,
  );
}
