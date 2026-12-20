import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/images.dart';
import '_support/posts.dart';

/// §759 E-Hentai pool grid thumbs in error (Okami
/// 2026-12-19 23:48 CST): only the first tiles loaded in
/// grid mode while reader modes loaded. Grid stacked the
/// same shared sprite sheet twice per tile (sample +
/// low-res preview), held a second resized decode of the
/// huge sheet, and each tile's 15s timeout evicted the
/// shared sheet for every other tile.
void main() {
  testWidgets('grid sprite tiles: one crop each, no warning at 16s', (
    tester,
  ) async {
    const String sheet = 'https://x.hath.network/s759.webp';
    Widget tile(int page) {
      final String sprite = '$sheet#ehcrop=${page * 200}-0-200-277';
      return SizedBox(
        width: 120,
        height: 160,
        child: RawPostImageWidget(
          size: PostImageSize.preview,
          fit: BoxFit.cover,
          post: samplePost(
            id: page,
            sample: sprite,
            preview: sprite,
            width: 200,
            height: 277,
          ),
        ),
      );
    }

    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: const PendingImageCacheManager(),
        child: MaterialApp(
          home: Scaffold(body: Row(children: [tile(1), tile(2), tile(3)])),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    // Exactly one sprite paint per tile: no stacked
    // sample+preview duplicate of the shared sheet.
    expect(find.byType(MediaSpriteCropImage), findsNWidgets(3));
    // Past the old 15s per-tile timeout the shared sheet
    // is still loading, never the warning icon.
    await tester.pump(const Duration(seconds: 16));
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byType(MediaSpriteCropImage), findsNWidgets(3));
  });
}
