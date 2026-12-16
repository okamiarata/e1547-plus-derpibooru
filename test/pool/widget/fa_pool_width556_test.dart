import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// §556: FurAffinity pool pages did not adapt to the width.
/// A list post's sample is its gallery thumbnail with the
/// cropped list dimensions (height capped at 200); the
/// reader must paint the @600 detail thumb at the page's
/// real aspect, full width, in vertical and sideways alike.
void main() {
  const String thumb = 'https://t.furaffinity.net/65413732@200-1781992870.jpg';
  Post faPage() => samplePost(
    id: 65413732,
    file: null,
    sample: thumb,
    preview: thumb,
    // Cropped list display box, not the page's real size.
    width: 151,
    height: 200,
  );

  test('FA pool page reads down at the file tier (@600)', () {
    expect(postComicReadDownSize(faPage()), PostImageSize.file);
    expect(
      postImageDisplayUrl(faPage(), PostImageSize.file),
      'https://t.furaffinity.net/65413732@600-1781992870.jpg',
    );
    // A post with a real sample keeps the sample tier.
    final Post other = samplePost(
      file: 'https://example.com/full.jpg',
      sample: 'https://example.com/sample.jpg',
      preview: 'https://example.com/preview.jpg',
    );
    expect(postComicReadDownSize(other), PostImageSize.sample);
    expect(
      postImageDisplayUrl(other, PostImageSize.sample),
      'https://example.com/sample.jpg',
    );
  });

  setUpAll(initializeTestApp);

  for (final ComicViewMode mode in [
    ComicViewMode.vertical,
    ComicViewMode.lateral,
  ]) {
    displayTest('FA pool page spans the full width ($mode)', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final TestEnvironment env = await TestEnvironment.start(
        host: 'https://www.furaffinity.net',
      );
      await tester.pumpWidget(
        env.app(
          Scaffold(
            body: PoolPostsView(
              posts: [faPage()],
              mode: mode,
              onTapPost: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      final Size tile = tester.getSize(find.byType(PostComicTile));
      expect(tile.width, 400, reason: '$mode page must adapt to the width');
      // The painted tier is the @600 detail thumb, never the
      // cropped list thumbnail.
      expect(
        tester.widget<PostComicTile>(find.byType(PostComicTile)).size,
        PostImageSize.file,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () =>
            env.dispose().timeout(const Duration(seconds: 5), onTimeout: () {}),
      );
    });
  }
}
