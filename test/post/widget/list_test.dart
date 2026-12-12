import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Okami, 2026-12-12: WildDream Favorites loaded fine under
  // a "did not answer" banner from a background leg.
  test('error banner only when no posts are on screen', () {
    final Object error = Exception('background leg failed');
    expect(postListShowsErrorBanner(hasPosts: true, error: error), isFalse);
    expect(postListShowsErrorBanner(hasPosts: false, error: error), isTrue);
    expect(postListShowsErrorBanner(hasPosts: false, error: null), isFalse);
    expect(postListShowsErrorBanner(hasPosts: true, error: null), isFalse);
  });
}
