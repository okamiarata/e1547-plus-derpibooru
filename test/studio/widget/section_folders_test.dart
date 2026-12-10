import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  testWidgets('folder dialog offers file URL and post cover sources', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        const SectionFoldersPage(section: 'notes', label: 'Journal / Notes'),
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    expect(find.text('Cover image URL (optional)'), findsNothing);
    expect(find.text('Cover: file / URL / post'), findsOneWidget);
    await tester.tap(find.text('Cover: file / URL / post'));
    await tester.pumpAndSettle();
    expect(find.text('Image URL'), findsOneWidget);
    expect(find.text('Post link'), findsOneWidget);
    expect(find.text('File'), findsOneWidget);
    await tester.tap(find.text('File'));
    await tester.pumpAndSettle();
    expect(find.text('Pick a file'), findsOneWidget);
  });

  testWidgets('opened folder shows subfolders and assigned journal item', (
    tester,
  ) async {
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    final int noteId = await repository.insertNote(
      StudioNote(
        title: 'Folder journal',
        body: 'Inside the folder',
        type: StudioNoteType.journal,
      ),
    );
    const SectionFolder folder = SectionFolder(
      id: 'notes-open-folder',
      section: 'notes',
      title: 'Trips',
    );
    const SectionFolder child = SectionFolder(
      id: 'notes-open-child',
      section: 'notes',
      title: 'Beach',
      parentId: 'notes-open-folder',
    );
    await SectionFoldersStore.add(folder);
    await SectionFoldersStore.add(child);
    await SectionFoldersStore.assignItem(
      section: 'notes',
      itemId: '$noteId',
      folderId: folder.id,
      moveExisting: true,
    );
    addTearDown(() async {
      await SectionFoldersStore.remove(child.id);
      await SectionFoldersStore.remove(folder.id);
    });

    await tester.pumpWidget(
      wrap(
        const SectionFoldersPage(
          section: 'notes',
          label: 'Trips',
          parentId: 'notes-open-folder',
        ),
      ),
    );
    await env.settle(tester, animating: true);

    expect(find.text('Items'), findsOneWidget);
    expect(find.textContaining('Folder journal'), findsOneWidget);

    await tester.tap(find.textContaining('Folder journal'));
    await env.settle(tester, animating: true);
    expect(find.byType(JournalDetailPage), findsOneWidget);
    await tester.pageBack();
    await env.settle(tester, animating: true);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Subfolders'), findsOneWidget);
    expect(find.textContaining('Beach'), findsOneWidget);
  });

  testWidgets('opened folders resolve assigned items in every section', (
    tester,
  ) async {
    final StudioRepository studio = StudioRepository(database: env.sqlite);
    final CharacterRepository characters = CharacterRepository(
      database: env.sqlite,
    );
    final Map<String, (String, int)> seeded = {
      'characters': (
        'Folder character',
        await characters.insert(StudioCharacter(name: 'Folder character')),
      ),
      'references': (
        'Folder reference',
        await studio.insertReference(
          StudioReference(title: 'Folder reference'),
        ),
      ),
      'materials': (
        'Folder material',
        await studio.insertMaterial(StudioMaterial(name: 'Folder material')),
      ),
      'stories': (
        'Folder story',
        await characters.insertStory(CharacterStory(title: 'Folder story')),
      ),
      'lore': (
        'Folder lore',
        await studio.insertLoreEntry(LoreEntry(title: 'Folder lore')),
      ),
      'contacts': (
        'Folder contact',
        await ContactRepository(
          database: env.sqlite,
        ).insert(Contact(name: 'Folder contact')),
      ),
      'projects': (
        'Folder project',
        await studio.insertWork(
          StudioWork(title: 'Folder project', kind: StudioWorkKind.project),
        ),
      ),
      'requests': (
        'Folder request',
        await studio.insertWork(StudioWork(title: 'Folder request')),
      ),
      'finished': (
        'Folder finished',
        await studio.insertWork(
          StudioWork(title: 'Folder finished', status: StudioWorkStatus.done),
        ),
      ),
      'unfinished': (
        'Folder unfinished',
        await studio.insertWork(StudioWork(title: 'Folder unfinished')),
      ),
      'custom-templates': (
        'Folder template',
        await studio.insertTemplate(StudioTemplate(name: 'Folder template')),
      ),
      for (final PublishedWorkKind kind in PublishedWorkKind.values)
        publishedFolderSection(kind): (
          'Folder ${kind.label}',
          await studio.insertManualPublished(
            ManualPublishedWork(title: 'Folder ${kind.label}', kind: kind),
          ),
        ),
    };
    for (final MapEntry<String, (String, int)> entry in seeded.entries) {
      final SectionFolder folder = SectionFolder(
        id: '${entry.key}-open-folder',
        section: entry.key,
        title: '${entry.key} folder',
        itemIds: ['${entry.value.$2}'],
      );
      await SectionFoldersStore.add(folder);
      addTearDown(() => SectionFoldersStore.remove(folder.id));

      await tester.pumpWidget(
        wrap(
          SectionFoldersPage(
            section: entry.key,
            label: folder.title,
            parentId: folder.id,
          ),
        ),
      );
      await env.settle(tester, animating: true);
      expect(find.text('Items'), findsOneWidget, reason: entry.key);
      expect(
        find.textContaining(entry.value.$1),
        findsOneWidget,
        reason: entry.key,
      );
    }
  });

  test('legacy coverUrl migrates and new cover kinds roundtrip', () {
    final SectionFolder legacy = SectionFolder.fromJson({
      'id': 'legacy',
      'section': 'characters',
      'title': 'Legacy',
      'coverUrl': 'https://x/cover.jpg',
    });
    expect(legacy.cover, NoteImage.url('https://x/cover.jpg'));

    for (final NoteImage cover in [
      NoteImage.file('cover.png'),
      NoteImage.url('https://x/cover.jpg'),
      NoteImage.post('https://e621.net/posts/9'),
    ]) {
      final SectionFolder folder = SectionFolder(
        id: 'folder-${cover.kind}',
        section: 'lore',
        title: 'Folder',
        cover: cover,
      );
      expect(SectionFolder.fromJson(folder.toJson()).cover, cover);
    }
  });

  test('store update persists a changed cover kind', () async {
    const SectionFolder folder = SectionFolder(
      id: 'cover-update',
      section: 'references',
      title: 'Refs',
      cover: NoteImage(kind: 'url', value: 'https://x/old.jpg'),
    );
    await SectionFoldersStore.add(folder);
    await SectionFoldersStore.update(
      folder.copyWith(cover: NoteImage.file('new-cover.png')),
    );
    expect(
      (await SectionFoldersStore.byId(folder.id))?.cover,
      NoteImage.file('new-cover.png'),
    );
    await SectionFoldersStore.remove(folder.id);
  });

  test('assignItem moves an item between folder and root', () async {
    const SectionFolder first = SectionFolder(
      id: 'notes-first',
      section: 'notes',
      title: 'First',
    );
    const SectionFolder second = SectionFolder(
      id: 'notes-second',
      section: 'notes',
      title: 'Second',
    );
    await SectionFoldersStore.add(first);
    await SectionFoldersStore.add(second);
    await SectionFoldersStore.assignItem(
      section: 'notes',
      itemId: '42',
      folderId: first.id,
      moveExisting: true,
    );
    expect((await SectionFoldersStore.byId(first.id))?.itemIds, ['42']);
    await SectionFoldersStore.assignItem(
      section: 'notes',
      itemId: '42',
      folderId: second.id,
      moveExisting: true,
    );
    expect((await SectionFoldersStore.byId(first.id))?.itemIds, isEmpty);
    expect((await SectionFoldersStore.byId(second.id))?.itemIds, ['42']);
    await SectionFoldersStore.assignItem(
      section: 'notes',
      itemId: '42',
      moveExisting: true,
    );
    expect((await SectionFoldersStore.byId(second.id))?.itemIds, isEmpty);
    await SectionFoldersStore.remove(first.id);
    await SectionFoldersStore.remove(second.id);
  });
}
