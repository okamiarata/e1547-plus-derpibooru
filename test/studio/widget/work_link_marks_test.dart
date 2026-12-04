import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Work publish status <-> published-works marks (2026-12-04):
/// while a work is published each linked post carries a mark of
/// the link's kind, so it shows on that kind's page; unpublishing
/// clears it again — unless the user re-marked the post by hand.
/// The work detail's linked-post rows open the gallery detail
/// like the manual tiles. No live reads: link resolution answers
/// from a fake Dio, the browser launch is recorded on the
/// url_launcher channel.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late IdentityClient identities;
  late RouterDrawerController drawerController;
  late Directory supportDir;

  /// A 1x1 PNG, the bytes a stored local reference file carries
  /// (same image as the references tests store).
  final Uint8List pngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
    'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
  );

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
    identities = IdentityClient(database: env.sqlite);
    drawerController = RouterDrawerController(destinations: rootDestintations);
    supportDir = await Directory.systemTemp.createTemp('work-grids');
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
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          null,
        );
    identities.dispose();
    await env.dispose();
    await supportDir.delete(recursive: true);
  });

  setUp(() async {
    // Delete every work's rows directly instead of
    // repository.deleteWork: deleting a work removes its local
    // files through getApplicationSupportDirectory() (a platform
    // channel), which never answers inside the fake async zone
    // without a pump — the next test then hangs before its
    // first pump. The stored files are removed below with plain
    // dart:io instead.
    await env.sqlite.customStatement('DELETE FROM studio_work_links_table');
    await env.sqlite.customStatement('DELETE FROM studio_references_table');
    await env.sqlite.customStatement('DELETE FROM studio_notes_table');
    await env.sqlite.customStatement('DELETE FROM studio_tasks_table');
    await env.sqlite.customStatement('DELETE FROM studio_works_table');
    await repository.clearMark('derpibooru.org', 3942850);
    await repository.clearMark('derpibooru.org', 3942193);
    final Directory refsDir = Directory('${supportDir.path}/studio_references');
    if (refsDir.existsSync()) {
      for (final FileSystemEntity entity in refsDir.listSync()) {
        await entity.delete(recursive: true);
      }
    }
  });

  StudioWorkLink commissionLink({int postId = 3942850}) => StudioWorkLink(
    workId: 0,
    host: 'derpibooru.org',
    postId: postId,
    url: 'https://derpibooru.org/images/$postId',
    title: 'Post #$postId on derpibooru.org',
    kind: PublishedWorkKind.commission,
  );

  Future<StudioWork> insertWork({
    StudioWorkStatus status = StudioWorkStatus.done,
    StudioWorkLink? link,
  }) async {
    final int id = await repository.insertWork(StudioWork(title: 'W'));
    if (link != null) {
      await repository.insertWorkLink(link.copyWith(workId: id));
    }
    StudioWork work = (await repository.getWork(id))!;
    if (status != work.status) {
      await repository.setWorkStatus(work, status);
      work = (await repository.getWork(id))!;
    }
    return work;
  }

  /// The link resolver, answering the one Philomena link from a
  /// fake Dio (the same inline image as the references tests).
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

  Widget wrapDetail(int workId, {PublicationLinkResolver? linkResolver}) =>
      env.app(
        WorkDetailPage(workId: workId, linkResolver: linkResolver),
        providers: [
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
          Provider<AppStorage>.value(value: storage),
        ],
      );

  group('work publish status syncs link marks', () {
    test('publishing a work marks its linked posts', () async {
      final StudioWork work = await insertWork(link: commissionLink());
      await repository.setWorkStatus(work, StudioWorkStatus.published);

      expect(
        (await repository.getMark('derpibooru.org', 3942850))?.kind,
        PublishedWorkKind.commission,
      );
    });

    test('unpublishing clears the mark again', () async {
      final StudioWork work = await insertWork(link: commissionLink());
      await repository.setWorkStatus(work, StudioWorkStatus.published);
      expect(await repository.getMark('derpibooru.org', 3942850), isNotNull);
      await repository.setWorkStatus(work, StudioWorkStatus.done);

      expect(await repository.getMark('derpibooru.org', 3942850), isNull);
    });

    test('unpublishing keeps a hand re-marked post', () async {
      final StudioWork work = await insertWork(link: commissionLink());
      await repository.setWorkStatus(work, StudioWorkStatus.published);
      // The user re-marks the post to another kind on the
      // published page; unpublishing must leave that alone.
      await repository.setMark(
        'derpibooru.org',
        3942850,
        PublishedWorkKind.artwork,
      );
      await repository.setWorkStatus(work, StudioWorkStatus.done);

      expect(
        (await repository.getMark('derpibooru.org', 3942850))?.kind,
        PublishedWorkKind.artwork,
      );
    });

    test('markWorkPublished marks linked posts too', () async {
      final StudioWork work = await insertWork(link: commissionLink());
      await repository.markWorkPublished(
        work,
        'https://derpibooru.org/images/3942850',
      );

      expect(
        (await repository.getMark('derpibooru.org', 3942850))?.kind,
        PublishedWorkKind.commission,
      );
    });

    test('a link without a post id marks nothing', () async {
      final StudioWork work = await insertWork(
        link: StudioWorkLink(
          workId: 0,
          url: 'https://example.com/some-post',
          title: 'Elsewhere',
        ),
      );
      await repository.setWorkStatus(work, StudioWorkStatus.published);

      expect(await repository.allMarks('derpibooru.org'), isEmpty);
    });

    test('clearWorkLinkMark keeps a re-marked post', () async {
      await repository.setMark(
        'derpibooru.org',
        3942850,
        PublishedWorkKind.artwork,
      );
      await repository.clearWorkLinkMark(commissionLink());
      expect(
        (await repository.getMark('derpibooru.org', 3942850))?.kind,
        PublishedWorkKind.artwork,
      );

      await repository.setMark(
        'derpibooru.org',
        3942850,
        PublishedWorkKind.commission,
      );
      await repository.clearWorkLinkMark(commissionLink());
      expect(await repository.getMark('derpibooru.org', 3942850), isNull);
    });
  });

  group('work detail link rows', () {
    testWidgets('linking a post to a published work sets the mark', (
      tester,
    ) async {
      final StudioWork work = await insertWork(
        status: StudioWorkStatus.published,
      );
      await tester.pumpWidget(
        wrapDetail(work.id!, linkResolver: fakeResolver()),
      );
      await env.settle(tester);
      await tester.scrollUntilVisible(
        find.byTooltip('Link a published work'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byTooltip('Link a published work'));
      await env.settle(tester);
      expect(find.text('Link a published work'), findsOneWidget);

      await tester.tap(find.byType(DropdownButtonFormField<PublishedWorkKind>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Commission'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'https://derpibooru.org/images/3942850',
      );
      await tester.tap(find.text('Add link'));
      await env.settle(tester, animating: true);

      expect(
        (await repository.getMark('derpibooru.org', 3942850))?.kind,
        PublishedWorkKind.commission,
      );
      expect(find.text('Post #3942850 on derpibooru.org'), findsOneWidget);
    });

    testWidgets('removing the link clears the mark', (tester) async {
      final StudioWork work = await insertWork(
        status: StudioWorkStatus.published,
        link: commissionLink(),
      );
      expect(await repository.getMark('derpibooru.org', 3942850), isNotNull);
      await tester.pumpWidget(
        wrapDetail(work.id!, linkResolver: fakeResolver()),
      );
      await env.settle(tester);
      await tester.scrollUntilVisible(
        find.text('Post #3942850 on derpibooru.org'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byTooltip('Remove link'));
      await env.settle(tester);
      await tester.tap(find.text('Remove'));
      await env.settle(tester, animating: true);

      expect(await repository.getMark('derpibooru.org', 3942850), isNull);
      expect(find.text('Post #3942850 on derpibooru.org'), findsNothing);
    });

    testWidgets('tapping a linked post opens the gallery detail', (
      tester,
    ) async {
      final StudioWork work = await insertWork(
        status: StudioWorkStatus.published,
        link: commissionLink(postId: 3942193),
      );
      // The whole detail page fits in a tall viewport, so the
      // tile is tappable without scrolling: scrolling to it
      // would stop at the grid's own scrollable instead of the
      // page list.
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        wrapDetail(work.id!, linkResolver: fakeResolver()),
      );
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Post #3942193 on derpibooru.org'));
      await env.settle(tester, animating: true);

      expect(find.byType(PostDetail), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('an unresolvable linked post falls back to the browser', (
      tester,
    ) async {
      final List<String> launched = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            (MethodCall call) async {
              if (call.method == 'launch') {
                launched.add((call.arguments as Map)['url'] as String);
                return true;
              }
              return null;
            },
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/url_launcher'),
              null,
            ),
      );
      final StudioWork work = await insertWork(
        link: StudioWorkLink(
          workId: 0,
          host: 'example.com',
          url: 'https://example.com/some-post',
          title: 'Elsewhere post',
        ),
      );
      // Tall viewport, like the tapping test: the tile's title
      // sits at the bottom of its grid tile, below the fold in
      // the default viewport, and scrolling stops at the grid's
      // own scrollable.
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        wrapDetail(work.id!, linkResolver: fakeResolver()),
      );
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Elsewhere post'));
      await env.settle(tester, animating: true);

      expect(launched, ['https://example.com/some-post']);
      expect(find.byType(PostDetail), findsNothing);
    });
  });

  group('work detail grids and list strips (no lists)', () {
    Widget wrapList({PublicationLinkResolver? linkResolver}) => env.app(
      WorksPage(
        kinds: const [StudioWorkKind.request],
        title: 'Requests',
        linkResolver: linkResolver,
      ),
      providers: [
        ChangeNotifierProvider<RouterDrawerController>.value(
          value: drawerController,
        ),
        ChangeNotifierProvider<IdentityClient>.value(value: identities),
        Provider<AppStorage>.value(value: storage),
      ],
    );

    Future<void> addFileReference(int workId, String title) async {
      final String fileName = await repository.storeLocalReferenceBytes(
        pngBytes,
        'ref.png',
      );
      await repository.insertReference(
        StudioReference(
          title: title,
          kind: StudioReferenceKind.file,
          path: fileName,
          workId: workId,
        ),
      );
    }

    testWidgets('detail page renders references as a grid', (tester) async {
      final StudioWork work = await insertWork();
      await tester.runAsync(() => addFileReference(work.id!, 'Ref file'));
      await repository.insertReference(
        StudioReference(
          title: 'Ref link',
          path: 'https://derpibooru.org/images/3942193',
          workId: work.id,
        ),
      );
      await tester.pumpWidget(
        wrapDetail(work.id!, linkResolver: fakeResolver()),
      );
      await env.settle(tester, animating: true);
      await tester.scrollUntilVisible(
        find.text('References'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );

      expect(find.byType(GridView), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      // The file reference shows its local image (the resolved
      // link reference renders its own post image too, so the
      // file image is asserted by type, not by count).
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Image && widget.image is FileImage,
        ),
        findsOneWidget,
      );
      expect(find.byType(PostImageTile), findsOneWidget);
      expect(find.text('Ref file'), findsOneWidget);
      expect(find.text('Ref link'), findsOneWidget);
    });

    testWidgets('detail page renders published works as a grid', (
      tester,
    ) async {
      final StudioWork work = await insertWork(
        link: commissionLink(postId: 3942193),
      );
      await tester.pumpWidget(
        wrapDetail(work.id!, linkResolver: fakeResolver()),
      );
      await env.settle(tester, animating: true);
      await tester.scrollUntilVisible(
        find.text('Published works'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );

      expect(find.byType(GridView), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      expect(find.byType(PostImageTile), findsOneWidget);
      expect(find.byTooltip('Remove link'), findsOneWidget);
    });

    testWidgets('list row shows thumbnails and a +N chip', (tester) async {
      final StudioWork work = await insertWork();
      await tester.runAsync(() async {
        await addFileReference(work.id!, 'Ref one');
        await addFileReference(work.id!, 'Ref two');
      });
      await repository.insertReference(
        StudioReference(
          title: 'Ref link',
          path: 'https://derpibooru.org/images/3942193',
          workId: work.id,
        ),
      );
      await repository.insertWorkLink(
        commissionLink(postId: 3942193).copyWith(workId: work.id),
      );
      await tester.pumpWidget(wrapList(linkResolver: fakeResolver()));
      await env.settle(tester, animating: true);

      // Four attachments, three thumbnails: two local files and
      // the resolved link reference; the work link counts but
      // its thumbnail does not fit. (The link thumbnail is a
      // CachedNetworkImage, whose Image counts too — so the
      // file thumbnails are asserted by provider type.)
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Image && widget.image is FileImage,
        ),
        findsNWidgets(2),
      );
      expect(find.byType(CachedNetworkImage), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
    });

    testWidgets('list row with no attachments shows no strip', (tester) async {
      await insertWork();
      await tester.pumpWidget(wrapList());
      await env.settle(tester, animating: true);

      expect(find.byType(ClipRRect), findsNothing);
      expect(find.textContaining('+'), findsNothing);
    });

    testWidgets('list row with thumbnail-less attachments shows the count', (
      tester,
    ) async {
      final StudioWork work = await insertWork();
      await repository.insertReference(
        StudioReference(
          title: 'Board one',
          path: 'https://example.com/board-one',
          workId: work.id,
        ),
      );
      await repository.insertReference(
        StudioReference(
          title: 'Board two',
          path: 'https://example.com/board-two',
          workId: work.id,
        ),
      );
      await tester.pumpWidget(wrapList());
      await env.settle(tester, animating: true);

      expect(find.byType(ClipRRect), findsNothing);
      expect(find.text('2'), findsOneWidget);
    });
  });
}
