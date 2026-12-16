import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The References grid (round 24 + grid rework): every kind
/// renders as a gallery tile, a publication link resolves to the
/// post's real gallery tile, search and the chips still filter,
/// and tap/long-press open the viewer and the editor.
///
/// No live reads: the link resolution answers from a fake Dio,
/// images never load (the harness' NoImageCacheManager), and
/// the local file is a 1x1 PNG written into a mocked support
/// directory. The browser is never opened: the unresolved link
/// tile is asserted, never tapped.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late Directory supportDir;
  late String storedFileName;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = StudioRepository(database: env.sqlite);
    supportDir = await Directory.systemTemp.createTemp('references-grid');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall call) async {
            if (call.method == 'getApplicationSupportDirectory') {
              return supportDir.path;
            }
            return null;
          },
        );
    // A 1x1 PNG, stored through the repository like the editor's
    // file picker would store it.
    const String pngBase64 =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
        'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==';
    storedFileName = await repository.storeLocalReferenceBytes(
      base64Decode(pngBase64),
      'owo.png',
    );
    await repository.insertReference(
      StudioReference(
        title: 'File owo',
        kind: StudioReferenceKind.file,
        path: storedFileName,
        note: 'a local note',
        medium: StudioMedium.digital,
        categoryType: StudioReferenceCategory.tag,
        categoryValue: 'pony',
      ),
    );
    await repository.insertReference(
      StudioReference(
        title: 'Url owo',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/owo.png',
        medium: StudioMedium.traditional,
        categoryType: StudioReferenceCategory.custom,
        categoryValue: 'sketch',
      ),
    );
    await repository.insertReference(
      StudioReference(
        title: 'Video owo',
        kind: StudioReferenceKind.video,
        path: 'https://example.com/clip.mp4',
      ),
    );
    await repository.insertReference(
      StudioReference(
        title: 'Link owo',
        path: 'https://derpibooru.org/images/3942193',
        categoryType: StudioReferenceCategory.tag,
        categoryValue: 'pony',
      ),
    );
    await repository.insertReference(
      StudioReference(title: 'Board owo', path: 'https://example.com/a-board'),
    );
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await supportDir.delete(recursive: true);
    await env.dispose();
  });

  /// The link resolver, answering the one Philomena link from a
  /// fake Dio (the same inline image as the data-layer tests).
  PublicationLinkResolver fakeResolver() {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.toString() ==
              'https://derpibooru.org/api/v1/json/images/3942193') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'image': {
                    'id': 3942193,
                    'width': 1200,
                    'height': 900,
                    'mime_type': 'image/png',
                    'format': 'png',
                    'tags': ['oc', 'safe'],
                    'representations': {
                      'full':
                          'https://derpicdn.net/img/view/2026/1/1/3942193__full.png',
                      'medium':
                          'https://derpicdn.net/img/view/2026/1/1/3942193__medium.png',
                      'thumb':
                          'https://derpicdn.net/img/view/2026/1/1/3942193__thumb.png',
                    },
                    'uploader': 'okamiarata',
                    'created_at': '2026-01-01T00:00:00Z',
                    'score': 42,
                    'faves': 10,
                    'comment_count': 3,
                  },
                },
              ),
            );
            return;
          }
          handler.reject(
            DioException(
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 404),
              type: DioExceptionType.badResponse,
            ),
          );
        },
      ),
    );
    return PublicationLinkResolver(createDio: () => dio);
  }

  Widget wrap() => env.app(
    ReferencesPage(linkResolver: fakeResolver()),
    providers: [Provider<AppStorage>.value(value: storage)],
  );

  Future<void> pumpGrid(WidgetTester tester) async {
    // §575: taller surface so every post tile builds (the
    // 800x600 default left the third grid row unbuilt).
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap());
    await env.settle(tester, animating: true);
  }

  testWidgets('the grid renders every kind of reference', (tester) async {
    await pumpGrid(tester);
    expect(find.byType(GridView), findsOneWidget);
    expect(find.text('File owo'), findsOneWidget);
    expect(find.text('Url owo'), findsOneWidget);
    expect(find.text('Video owo'), findsOneWidget);
    expect(find.text('Link owo'), findsOneWidget);
    expect(find.text('Board owo'), findsOneWidget);
    // The video tile carries a play affordance.
    expect(find.byIcon(Icons.play_arrow), findsWidgets);
    // The unresolved link tile shows its domain, not a post.
    expect(find.text('example.com'), findsOneWidget);
    // The resolved link tile is the post's real gallery tile.
    expect(find.byType(PostImageTile), findsOneWidget);
    // The category strip is on the tiles, not a text list.
    expect(find.text('#pony'), findsWidgets);
    // §575: correct post design — ElementTile (cover fills,
    // translucent strip, bubble icon, white + and ⋮) for
    // file/url/video/board; the resolved post keeps its
    // gallery tile with the strip over it.
    expect(find.byType(ElementTile), findsWidgets);
    expect(find.byIcon(Icons.collections_bookmark), findsWidgets);
    final Finder whiteAdd = find.byWidgetPredicate(
      (w) => w is Icon && w.icon == Icons.add && w.color == Colors.white,
    );
    final Finder whiteMenu = find.byWidgetPredicate(
      (w) => w is Icon && w.icon == Icons.more_vert && w.color == Colors.white,
    );
    expect(whiteAdd, findsWidgets);
    expect(whiteMenu, findsWidgets);
  });

  testWidgets('§591 every reference element is the same size', (tester) async {
    await pumpGrid(tester);
    final List<Size> sizes = [
      for (final Element element in find.byType(ElementTile).evaluate())
        tester.getSize(find.byWidget(element.widget)),
      tester.getSize(find.byType(PostImageTile)),
    ];
    expect(sizes.length, greaterThanOrEqualTo(5));
    for (final Size size in sizes) {
      expect(size.width, closeTo(sizes.first.width, 0.01));
      expect(size.height, closeTo(sizes.first.height, 0.01));
      expect(size.width / size.height, closeTo(1 / 1.2, 0.01));
    }
  });

  testWidgets('manually added files sit at the top of the grid', (
    tester,
  ) async {
    await pumpGrid(tester);
    // Row-major order of the built tiles: the local file first,
    // then the rest newest first (Board, Link, Video, Url — the
    // reverse of their insert order, since the file was inserted
    // first and is the oldest).
    const List<String> titles = [
      'File owo',
      'Board owo',
      'Link owo',
      'Video owo',
      'Url owo',
    ];
    // §575/§591: strip-text tops differ per tile kind; a
    // tile precedes the next when its row is clearly above
    // (dy differs by more than strip jitter) or same row
    // and left of it. Fixed bands misgroup rows whose
    // height is not a divisor of the band.
    final List<Offset> tops = [
      for (final String title in titles) tester.getTopLeft(find.text(title)),
    ];
    for (int i = 0; i + 1 < tops.length; i++) {
      final bool before =
          tops[i].dy < tops[i + 1].dy - 40 ||
          ((tops[i].dy - tops[i + 1].dy).abs() <= 40 &&
              tops[i].dx < tops[i + 1].dx);
      expect(
        before,
        isTrue,
        reason:
            '${titles[i]} ${tops[i]} should precede ${titles[i + 1]} ${tops[i + 1]}',
      );
    }
  });

  testWidgets('search filters by title', (tester) async {
    await pumpGrid(tester);
    await tester.enterText(find.byType(TextField), 'File');
    await env.settle(tester, animating: true);
    expect(find.text('File owo'), findsOneWidget);
    expect(find.text('Url owo'), findsNothing);
    expect(find.text('Link owo'), findsNothing);
  });

  testWidgets('the medium and category chips still filter', (tester) async {
    await pumpGrid(tester);
    await tester.tap(find.text('Digital'));
    await env.settle(tester, animating: true);
    expect(find.text('File owo'), findsOneWidget);
    expect(find.text('Url owo'), findsNothing);
    expect(find.text('Video owo'), findsNothing);
    await tester.tap(find.text('All media'));
    await tester.tap(find.text('#pony'));
    await env.settle(tester, animating: true);
    expect(find.text('File owo'), findsOneWidget);
    expect(find.text('Link owo'), findsOneWidget);
    expect(find.text('Url owo'), findsNothing);
  });

  testWidgets('long-press opens the editor', (tester) async {
    await pumpGrid(tester);
    // The first row sits below the fold once the category chips
    // show: scroll the tile into view before the gesture.
    await tester.ensureVisible(find.text('File owo'));
    await tester.pump();
    await tester.longPress(find.text('File owo'));
    await env.settle(tester, animating: true);
    expect(find.text('Edit reference'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'File owo'), findsOneWidget);
  });

  testWidgets('tap on a file tile opens the viewer', (tester) async {
    await pumpGrid(tester);
    await tester.ensureVisible(find.text('File owo'));
    await tester.pump();
    await tester.tap(find.text('File owo'));
    await env.settle(tester, animating: true);
    expect(find.byType(ReferenceViewerPage), findsOneWidget);
    expect(find.byTooltip('Edit reference'), findsOneWidget);
    // The media fills the first screen, so the title, note and
    // details below it only build once scrolled into view.
    await tester.scrollUntilVisible(find.text('a local note'), 300);
    expect(find.text('a local note'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Category'), 300);
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
  });

  testWidgets('tap on a resolved link tile opens the gallery detail', (
    tester,
  ) async {
    await pumpGrid(tester);
    await tester.ensureVisible(find.text('Link owo'));
    await tester.pump();
    // Tap the tile itself: the strip title is IgnorePointer
    // and its center can land on the white menu buttons.
    await tester.tapAt(
      tester.getTopLeft(find.text('Link owo')) + const Offset(16, 8),
    );
    await env.settle(tester, animating: true);
    expect(find.byType(PostDetail), findsOneWidget);
    // The detail page schedules timers on dispose (its image
    // progress wrapper, and its queries' 1 ms delete timer):
    // dispose the tree inside the test and pump past them, as
    // displayTest does — or the teardown fails on the pending
    // timer (the same class of failure as the two known
    // pre-existing ones in route_test.dart).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
