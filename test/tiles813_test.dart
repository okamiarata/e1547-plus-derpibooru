import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§813 placeholder square list dims learn portrait aspect', () {
    // SoFurry list partials carry 400x400; the decoded
    // sample is portrait, so the tile must grow tall
    // instead of cropping with cover.
    expect(learnedTileAspect(1, 600, 900), closeTo(2 / 3, 0.001));
  });

  test('§813 layout-box landscape dims learn square aspect', () {
    // FurAffinity browse figures carry a landscape layout
    // box for a near-square work.
    expect(learnedTileAspect(2, 800, 760), closeTo(800 / 760, 0.001));
  });

  test('§813 correct list dims stay untouched', () {
    expect(learnedTileAspect(1.5, 1200, 800), isNull);
    expect(learnedTileAspect(1, 0, 0), isNull);
  });

  test('§813 extreme aspects clamp like gridAspectRatio', () {
    expect(learnedTileAspect(1, 100, 2000), 0.45);
    expect(learnedTileAspect(1, 2000, 100), 2.2);
  });
}
