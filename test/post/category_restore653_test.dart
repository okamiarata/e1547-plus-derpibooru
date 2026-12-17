import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §653: a restored/switched category query must select
/// its own chip — never All over Video results (captures
/// 1000118048–8050). Every chip token reads back.
void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;
  setUp(() async {
    env = await TestEnvironment.start(
      credentials: const Credentials(username: 'tester', password: 'key'),
      host: 'https://derpibooru.org',
    );
  });
  tearDown(() => env.dispose());

  test('§653 chip tokens round-trip for every category', () {
    expect(galleryContentTypeFromTags(''), GalleryContentType.all);
    expect(
      galleryContentTypeFromTags('animated:false'),
      GalleryContentType.image,
    );
    expect(galleryContentTypeFromTags('type:manga'), GalleryContentType.image);
    expect(
      galleryContentTypeFromTags('animated:true'),
      GalleryContentType.video,
    );
    expect(galleryContentTypeFromTags('type:video'), GalleryContentType.video);
    expect(
      galleryContentTypeFromTags('category:video'),
      GalleryContentType.video,
    );
    expect(galleryContentTypeFromTags('type:music'), GalleryContentType.music);
    expect(
      galleryContentTypeFromTags('category:music'),
      GalleryContentType.music,
    );
    expect(
      galleryContentTypeFromTags('type:reading'),
      GalleryContentType.reading,
    );
    expect(
      galleryContentTypeFromTags('category:writing'),
      GalleryContentType.reading,
    );
    expect(galleryContentTypeFromTags('type:web'), GalleryContentType.web);
    expect(
      galleryContentTypeFromTags('score:>20 animated:true'),
      GalleryContentType.video,
    );
  });

  displayTest('§653 bar syncs chip from restored Video query', (tester) async {
    final GalleryContentTypeController controller =
        GalleryContentTypeController();
    await tester.pumpWidget(
      env.app(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PostParamsController>.value(
              value: PostParamsController(
                initial: const PostParams(tags: 'animated:true'),
              ),
            ),
            ChangeNotifierProvider<GalleryContentTypeController>.value(
              value: controller,
            ),
          ],
          child: const Scaffold(body: GalleryContentTypeBar()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(controller.value, GalleryContentType.video);
  });
}
