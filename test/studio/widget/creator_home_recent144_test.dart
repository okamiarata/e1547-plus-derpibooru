import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §144: Creator Home Recent Comics, Recent Folders, Recent
/// Materials and Recent References, each with See all.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;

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

    await CreatorComicsStore.add(
      const CreatorComic(id: 'comic-144', title: 'Recent Comic 144'),
    );
    await CreatorComicsStore.add(
      const CreatorComic(
        id: 'comic-fiction-144',
        title: 'Fiction Comic 144',
        scope: 'fiction',
      ),
    );
    await SectionFoldersStore.add(
      const SectionFolder(
        id: 'folder-144',
        section: 'artworks',
        title: 'Recent Folder 144',
      ),
    );
    await SectionFoldersStore.add(
      const SectionFolder(
        id: 'folder-fiction-144',
        section: 'stories',
        title: 'Fiction Folder 144',
      ),
    );
    await repository.insertMaterial(
      StudioMaterial(
        name: 'Recent Material 144',
        category: 'Paper',
        link: 'https://example.com/material144',
      ),
    );
    await repository.insertReference(
      StudioReference(
        title: 'Recent Reference 144',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/ref144.png',
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CreatorHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
  }

  testWidgets('recent comics/folders/materials/references show', (
    tester,
  ) async {
    await pumpHome(tester);

    // At a glance: no Journal / Notes, NSFW or Materials cards.
    expect(find.text('Journal / Notes'), findsNothing);
    expect(find.text('NSFW'), findsNothing);
    expect(find.text('Materials'), findsNothing);
    expect(find.text('Open Requests'), findsOneWidget);
    expect(find.text('Open Projects'), findsOneWidget);
    expect(find.text('Open works'), findsNothing);
    expect(find.text('Recent Comics'), findsOneWidget);
    expect(find.textContaining('Recent Comic 144'), findsOneWidget);
    expect(find.textContaining('Fiction Comic 144'), findsNothing);

    expect(find.text('Recent Folders'), findsOneWidget);
    expect(find.textContaining('Recent Folder 144'), findsOneWidget);
    expect(find.textContaining('Fiction Folder 144'), findsNothing);

    expect(find.text('Recent Materials'), findsOneWidget);
    expect(find.textContaining('Recent Material 144'), findsWidgets);

    await tester.drag(find.byType(ListView).first, const Offset(0, -1200));
    await env.settle(tester, animating: true);
    expect(find.text('Recent References'), findsWidgets);
    expect(find.textContaining('Recent Reference 144'), findsWidgets);

    // One See all per recent section.
    expect(find.text('See all'), findsWidgets);
  });

  testWidgets('§590 Recent Materials has complete options on Home', (
    tester,
  ) async {
    await pumpHome(tester);

    expect(find.byTooltip('Material actions'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Material actions'));
    await tester.tap(find.byTooltip('Material actions'));
    await env.settle(tester, animating: true);

    for (final String label in <String>[
      'Open link',
      'Copy link',
      'Move to…',
      'Remove from folder',
      'Mark NSFW',
      'Providers / offers',
      'Rate purchase',
      'Share',
      'Export',
      'Edit',
      'Delete',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('Recent Comics See all opens Comics', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.text('See all').first);
    await env.settle(tester, animating: true);

    expect(find.text('Comics'), findsWidgets);
    expect(find.textContaining('Recent Comic 144'), findsWidgets);
  });
}
