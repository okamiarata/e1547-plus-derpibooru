import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Round 25, agent F item 6: the character editor's image-URL
/// field resolves post links through the shared resolver (a post
/// link stores the post's image URL, never the post page) and
/// refuses a non-image, non-post URL with a visible error.
/// Plain image URLs still store as-is.
///
/// No live reads: the resolver is injected (the editor's
/// [CharacterEditorPage.imageUrlResolver] seam), so no network
/// is touched.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository repository;

  /// The fake resolver: Derpibooru post links resolve to the
  /// post's image, direct image URLs pass through, anything
  /// else throws like [templateImageUrlForPaste] does.
  Future<String> fakeResolver(String url) async {
    if (url == 'https://derpibooru.org/images/3942850') {
      return 'https://derpicdn.net/img/view/2026/1/1/3942850__medium.png';
    }
    if (url.endsWith('.png') || url.endsWith('.jpg')) return url;
    throw const TemplateImageUrlException(
      'That is not an image link or a post link. Paste a direct '
      'image URL, or the link of a post on Derpibooru, e621, '
      'FurAffinity or Twitter.',
    );
  }

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = CharacterRepository(database: env.sqlite);
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await env.sqlite.customStatement('DELETE FROM characters_table');
  });

  Widget wrapEditor() => env.app(
    CharacterEditorPage(imageUrlResolver: fakeResolver),
    providers: [Provider<AppStorage>.value(value: storage)],
  );

  /// A tall surface so the whole editor form builds at once.
  void tallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  Finder fieldWithLabel(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  Future<void> openEditor(WidgetTester tester) async {
    tallSurface(tester);
    await tester.pumpWidget(wrapEditor());
    await env.settle(tester, animating: true);
    expect(find.text('New character'), findsOneWidget);
    await tester.enterText(fieldWithLabel('Name *'), 'Luna');
  }

  Future<void> addImageUrl(WidgetTester tester, String url) async {
    await tester.enterText(fieldWithLabel('Add image from URL'), url);
    await tester.tap(find.byTooltip('Add image URL'));
    await env.settle(tester, animating: true);
  }

  testWidgets('a post link stores the post image URL', (tester) async {
    await openEditor(tester);
    await addImageUrl(tester, 'https://derpibooru.org/images/3942850');
    expect(find.textContaining('That is not an image link'), findsNothing);
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final List<StudioCharacter> all = await repository.all();
      expect(all.length, 1);
      expect(all.single.images.length, 1);
      expect(
        all.single.images.single.path,
        'https://derpicdn.net/img/view/2026/1/1/3942850__medium.png',
      );
    });
  });

  testWidgets('a direct image URL still stores as-is', (tester) async {
    await openEditor(tester);
    await addImageUrl(tester, 'https://example.com/luna.png');
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final List<StudioCharacter> all = await repository.all();
      expect(all.single.images.single.path, 'https://example.com/luna.png');
    });
  });

  testWidgets('a non-image, non-post URL shows a visible error', (
    tester,
  ) async {
    await openEditor(tester);
    await addImageUrl(tester, 'https://example.com/about');
    expect(
      find.textContaining('That is not an image link or a post link'),
      findsOneWidget,
    );
    // Nothing was added: saving stores no image.
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final List<StudioCharacter> all = await repository.all();
      expect(all.single.images, isEmpty);
    });
  });
}
