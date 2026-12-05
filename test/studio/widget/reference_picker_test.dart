import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The reference picker (work detail References + → Pick one):
/// the library as a grid with checkboxes, already-linked
/// references marked and unpickable, Link linking only the
/// chosen ones — plus the work detail + menu itself (Pick one /
/// New, and the Notes + untouched).
///
/// No live reads: the link resolution answers from a fake Dio,
/// images never load (the harness' NoImageCacheManager).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late int workId;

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
    workId = await repository.insertWork(StudioWork(title: 'Test work'));
    await repository.insertReference(
      StudioReference(
        title: 'Url one',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/one.png',
        medium: StudioMedium.digital,
        categoryType: StudioReferenceCategory.tag,
        categoryValue: 'pony',
      ),
    );
    await repository.insertReference(
      StudioReference(
        title: 'Url two',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/two.png',
        medium: StudioMedium.traditional,
      ),
    );
    await repository.insertReference(
      StudioReference(
        title: 'Link one',
        path: 'https://derpibooru.org/images/3942193',
        categoryType: StudioReferenceCategory.tag,
        categoryValue: 'pony',
      ),
    );
    await repository.insertReference(
      StudioReference(
        title: 'Already linked',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/linked.png',
        workId: workId,
      ),
    );
  });

  tearDownAll(() => env.dispose());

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

  Widget wrapPicker() => env.app(
    ReferencePickerPage(workId: workId, linkResolver: fakeResolver()),
    providers: [Provider<AppStorage>.value(value: storage)],
  );

  Widget wrapWorkDetail() => env.app(
    WorkDetailPage(workId: workId),
    providers: [Provider<AppStorage>.value(value: storage)],
  );

  Future<void> pumpPicker(WidgetTester tester) async {
    await tester.pumpWidget(wrapPicker());
    await env.settle(tester, animating: true);
  }

  Future<void> pumpWorkDetail(WidgetTester tester) async {
    await tester.pumpWidget(wrapWorkDetail());
    await env.settle(tester, animating: true);
  }

  /// The checkboxes on the picker grid: [checked] checked and
  /// disabled (already-linked references), [selected] checked
  /// and enabled (chosen in this session), [unchecked] unchecked
  /// and enabled.
  void expectCheckboxes({
    required int checked,
    required int unchecked,
    int selected = 0,
  }) {
    final List<Checkbox> boxes = find
        .byType(Checkbox)
        .evaluate()
        .map((e) => e.widget as Checkbox)
        .toList();
    expect(
      boxes.where((b) => b.value == true && b.onChanged == null).length,
      checked,
    );
    expect(
      boxes.where((b) => b.value == true && b.onChanged != null).length,
      selected,
    );
    expect(
      boxes.where((b) => b.value == false && b.onChanged != null).length,
      unchecked,
    );
  }

  testWidgets('picker marks already-linked references', (tester) async {
    await pumpPicker(tester);
    expect(find.text('Url one'), findsOneWidget);
    expect(find.text('Url two'), findsOneWidget);
    expect(find.text('Link one'), findsOneWidget);
    expect(find.text('Already linked'), findsOneWidget);
    expect(find.text('Linked'), findsOneWidget);
    expectCheckboxes(checked: 1, unchecked: 3);
    expect(find.text('Link'), findsOneWidget);
  });

  testWidgets('already-linked references cannot be picked', (tester) async {
    await pumpPicker(tester);
    await tester.ensureVisible(find.text('Already linked'));
    await tester.pump();
    await tester.tap(find.text('Already linked'), warnIfMissed: false);
    await env.settle(tester, animating: true);
    // No selection: the Link button stays plain and disabled.
    expect(find.text('Link'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(
            find.ancestor(
              of: find.text('Link'),
              matching: find.byType(TextButton),
            ),
          )
          .onPressed,
      isNull,
    );
    expectCheckboxes(checked: 1, unchecked: 3);
  });

  testWidgets('picker search and medium filter still work', (tester) async {
    await pumpPicker(tester);
    await tester.enterText(find.byType(TextField), 'Url');
    await env.settle(tester, animating: true);
    expect(find.text('Url one'), findsOneWidget);
    expect(find.text('Url two'), findsOneWidget);
    expect(find.text('Link one'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('Digital'));
    await env.settle(tester, animating: true);
    expect(find.text('Url one'), findsOneWidget);
    expect(find.text('Url two'), findsNothing);
  });

  testWidgets('picking links only the chosen references', (tester) async {
    await pumpPicker(tester);
    await tester.ensureVisible(find.text('Url one'));
    await tester.pump();
    await tester.tap(find.text('Url one'));
    await tester.ensureVisible(find.text('Link one'));
    await tester.pump();
    await tester.tap(find.text('Link one'));
    await env.settle(tester, animating: true);
    expect(find.text('Link (2)'), findsOneWidget);
    expectCheckboxes(checked: 1, selected: 2, unchecked: 1);
    await tester.tap(find.text('Link (2)'));
    await env.settle(tester, animating: true);
    expect(find.byType(ReferencePickerPage), findsNothing);
    final List<StudioReference> linked = await repository.allReferences(
      workId: workId,
    );
    expect(linked.map((r) => r.title).toSet(), {
      'Url one',
      'Link one',
      'Already linked',
    });
    // Linking files the reference under the work, like the
    // editor does for a new reference on a work.
    final StudioReference urlOne = linked.firstWhere(
      (r) => r.title == 'Url one',
    );
    expect(urlOne.categoryType, StudioReferenceCategory.work);
    expect(urlOne.categoryValue, isEmpty);
    final List<StudioReference> unlinked = await repository.allReferences();
    final StudioReference urlTwo = unlinked.firstWhere(
      (r) => r.title == 'Url two',
    );
    expect(urlTwo.workId, isNull);
  });

  testWidgets('work detail + offers Pick one and New', (tester) async {
    await pumpWorkDetail(tester);
    expect(find.text('References'), findsOneWidget);
    await tester.tap(find.byTooltip('Add references'));
    await env.settle(tester, animating: true);
    expect(find.text('Pick one'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    await tester.tap(find.text('Pick one'));
    await env.settle(tester, animating: true);
    expect(find.text('Pick references'), findsOneWidget);
  });

  testWidgets('work detail + New opens the editor pre-linked to the work', (
    tester,
  ) async {
    await pumpWorkDetail(tester);
    await tester.tap(find.byTooltip('Add references'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('New'));
    await env.settle(tester, animating: true);
    expect(find.text('New reference'), findsOneWidget);
    // The editor is pre-linked: its category is the work.
    expect(find.text('Work'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, 'Brand new');
    await tester.enterText(
      find.byType(TextField).at(1),
      'https://example.com/brand-new.png',
    );
    await tester.tap(find.byTooltip('Save reference'));
    await env.settle(tester, animating: true);
    final List<StudioReference> linked = await repository.allReferences(
      workId: workId,
    );
    expect(linked.map((r) => r.title), contains('Brand new'));
  });

  testWidgets('work detail Notes + still opens the note editor directly', (
    tester,
  ) async {
    await pumpWorkDetail(tester);
    // The Notes section sits below the fold: scroll until its +
    // is built before tapping it. The work-detail page has two
    // Scrollables (the page ListView and the references GridView),
    // so scrollUntilVisible's default find.byType(Scrollable) is
    // ambiguous — and naming the ListView fails too, because
    // ListView is not a Scrollable subtype (the Scrollable is
    // built internally). Anchor on the 'References' header instead:
    // it lives in the page ListView but outside the GridView, so
    // its ancestor Scrollable is exactly the page's.
    await tester.scrollUntilVisible(
      find.byTooltip('Add notes'),
      300,
      scrollable: find.ancestor(
        of: find.text('References'),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byTooltip('Add notes'));
    await env.settle(tester, animating: true);
    expect(find.text('New note'), findsOneWidget);
    expect(find.text('Pick one'), findsNothing);
  });
}
