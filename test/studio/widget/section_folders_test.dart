import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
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

  testWidgets('strip shows folders and select items moves them (§139)', (
    tester,
  ) async {
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    final int first = await repository.insertNote(
      StudioNote(title: 'Select me one', body: 'a'),
    );
    final int second = await repository.insertNote(
      StudioNote(title: 'Select me two', body: 'b'),
    );
    const SectionFolder folder = SectionFolder(
      id: 'notes-strip-folder',
      section: 'notes',
      title: 'Strip folder',
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() => SectionFoldersStore.remove(folder.id));

    await tester.pumpWidget(
      wrap(
        const Scaffold(
          body: SectionFoldersStrip(section: 'notes', label: 'Journal / Notes'),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Folders'), findsOneWidget);
    expect(find.textContaining('Strip folder'), findsOneWidget);
    expect(find.text('Select items'), findsOneWidget);

    await tester.tap(find.text('Select items'));
    await env.settle(tester, animating: true);
    await tester.tap(find.textContaining('Select me one'));
    await tester.tap(find.textContaining('Select me two'));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 items to…'), findsOneWidget);
    await tester.tap(find.text('Move 2 items to…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Strip folder').last);
    await tester.pumpAndSettle();
    expect(
      (await SectionFoldersStore.byId(folder.id))?.itemIds,
      containsAll(['$first', '$second']),
    );
  });

  testWidgets('opened folder + adds chosen items (§139)', (tester) async {
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    final int noteId = await repository.insertNote(
      StudioNote(title: 'Add me to folder', body: 'x'),
    );
    const SectionFolder folder = SectionFolder(
      id: 'notes-add-folder',
      section: 'notes',
      title: 'Add folder',
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() => SectionFoldersStore.remove(folder.id));

    await tester.pumpWidget(
      wrap(
        const SectionFoldersPage(
          section: 'notes',
          label: 'Add folder',
          parentId: 'notes-add-folder',
        ),
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('Add items to this folder'));
    await env.settle(tester, animating: true);
    await tester.tap(find.textContaining('Add me to folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 items to folder'));
    await env.settle(tester, animating: true);
    expect(
      (await SectionFoldersStore.byId(folder.id))?.itemIds,
      contains('$noteId'),
    );
  });

  testWidgets('marked source post resolves inside its folder (§140)', (
    tester,
  ) async {
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    await repository.setMark('bsky.app', 4242, PublishedWorkKind.artwork);
    final SectionFolder folder = SectionFolder(
      id: 'artworks-marked-folder',
      section: 'artworks',
      title: 'Furry marked',
      itemIds: [publishedPostFolderItemId('bsky.app', 4242)],
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() => SectionFoldersStore.remove(folder.id));

    await tester.pumpWidget(
      wrap(
        const SectionFoldersPage(
          section: 'artworks',
          label: 'Furry marked',
          parentId: 'artworks-marked-folder',
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.textContaining('#4242'), findsOneWidget);
    expect(find.textContaining('Missing item'), findsNothing);
    // No manual duplicate was created for the marked post.
    expect(
      (await repository.allManualPublished(
        kind: PublishedWorkKind.artwork,
      )).where((entry) => entry.postId == 4242),
      isEmpty,
    );
  });

  testWidgets('folder source post loads cover and opens (§149)', (
    tester,
  ) async {
    // Artworks folder (Okami 2026-12-12): the marked source
    // post showed a placeholder and did not open. It resolves
    // through the identity on its host now.
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    final IdentityClient identities = IdentityClient(database: env.sqlite);
    addTearDown(identities.dispose);
    final List<Identity> existing =
        await tester.runAsync(() => identities.all()) ?? <Identity>[];
    if (!existing.any((e) => e.username == 'user_34')) {
      await identities.add(
        const IdentityRequest(host: 'https://e926.net', username: 'user_34'),
      );
    }
    env.fake.state.posts[0]['uploader_id'] = 3044;
    await repository.setMark('e926.net', 1000, PublishedWorkKind.artwork);
    final SectionFolder folder = SectionFolder(
      id: 'artworks-source-open',
      section: 'artworks',
      title: 'Furry source',
      itemIds: [publishedPostFolderItemId('e926.net', 1000)],
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() => SectionFoldersStore.remove(folder.id));

    await tester.pumpWidget(
      env.app(
        const SectionFoldersPage(
          section: 'artworks',
          label: 'Furry source',
          parentId: 'artworks-source-open',
        ),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<RouterDrawerController>.value(
            value: RouterDrawerController(destinations: const []),
          ),
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
          Provider<ClientFactory>.value(
            value: _FakeHostClientFactory(env.fake.url),
          ),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    // Real cover image, not the placeholder icon.
    expect(find.byType(Image), findsWidgets);
    expect(find.textContaining('Missing item'), findsNothing);
    await tester.tap(find.byType(Image).first);
    await env.settle(tester, animating: true);
    expect(find.byType(PostDetail), findsOneWidget);
    await tester.pageBack();
    await env.settle(tester, animating: true);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 5, seconds: 1));
  });

  testWidgets('template in folder opens its detail (§149)', (tester) async {
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    final int templateId = await repository.insertTemplate(
      StudioTemplate(name: 'Wallpaper Android'),
    );
    final SectionFolder folder = SectionFolder(
      id: 'templates-uwu',
      section: 'custom-templates',
      title: 'uwu',
      itemIds: ['$templateId'],
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() => SectionFoldersStore.remove(folder.id));

    await tester.pumpWidget(
      wrap(
        const SectionFoldersPage(
          section: 'custom-templates',
          label: 'uwu',
          parentId: 'templates-uwu',
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.textContaining('Wallpaper Android'), findsOneWidget);
    await tester.tap(find.textContaining('Wallpaper Android'));
    await tester.pumpAndSettle();
    // Detail dialog: type/cost rows, no Edit from a folder.
    expect(find.text('Cost'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('comics folders visible and comic resolves inside (§140)', (
    tester,
  ) async {
    await CreatorComicsStore.add(
      const CreatorComic(id: 'comic-folder-1', title: 'Folder comic'),
    );
    const SectionFolder folder = SectionFolder(
      id: 'comics-creator-folder',
      section: 'comics-creator',
      title: 'Comic shelf',
      itemIds: ['comic-folder-1'],
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() => SectionFoldersStore.remove(folder.id));

    await tester.pumpWidget(wrap(const CreatorComicsPage()));
    await env.settle(tester, animating: true);
    expect(find.text('Folders'), findsOneWidget);
    expect(find.textContaining('Comic shelf'), findsOneWidget);
    expect(find.text('Select items'), findsOneWidget);

    await tester.pumpWidget(
      wrap(
        const SectionFoldersPage(
          section: 'comics-creator',
          label: 'Comic shelf',
          parentId: 'comics-creator-folder',
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.textContaining('Folder comic'), findsOneWidget);
    expect(find.textContaining('Missing item'), findsNothing);
  });

  testWidgets('folder item menu moves up/down/to and removes (§140)', (
    tester,
  ) async {
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    final int first = await repository.insertNote(
      StudioNote(title: 'Organize first', body: 'a'),
    );
    final int second = await repository.insertNote(
      StudioNote(title: 'Organize second', body: 'b'),
    );
    final SectionFolder folder = SectionFolder(
      id: 'notes-organize-folder',
      section: 'notes',
      title: 'Organize folder',
      itemIds: ['$first', '$second'],
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() => SectionFoldersStore.remove(folder.id));

    await tester.pumpWidget(
      wrap(
        const SectionFoldersPage(
          section: 'notes',
          label: 'Organize folder',
          parentId: 'notes-organize-folder',
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.byTooltip('Organize item'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Organize item').first);
    await tester.pumpAndSettle();
    expect(find.text('Move up'), findsOneWidget);
    expect(find.text('Move down'), findsOneWidget);
    expect(find.text('Move to…'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    await tester.tap(find.text('Move down'));
    await env.settle(tester, animating: true);
    expect((await SectionFoldersStore.byId(folder.id))?.itemIds, [
      '$second',
      '$first',
    ]);

    // The same item, now second, moves back up.
    await tester.tap(find.byTooltip('Organize item').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move up'));
    await env.settle(tester, animating: true);
    expect((await SectionFoldersStore.byId(folder.id))?.itemIds, [
      '$first',
      '$second',
    ]);

    // Move to… root removes it from the folder, item intact.
    await tester.tap(find.byTooltip('Organize item').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Root (no folder)'));
    await env.settle(tester, animating: true);
    expect((await SectionFoldersStore.byId(folder.id))?.itemIds, ['$second']);
    expect(find.textContaining('Organize second'), findsOneWidget);
  });

  test('folder reorder swaps siblings only (§140)', () async {
    const SectionFolder first = SectionFolder(
      id: 'notes-strip-first',
      section: 'notes',
      title: 'Strip first',
    );
    const SectionFolder second = SectionFolder(
      id: 'notes-strip-second',
      section: 'notes',
      title: 'Strip second',
    );
    const SectionFolder child = SectionFolder(
      id: 'notes-strip-child',
      section: 'notes',
      title: 'Strip child',
      parentId: 'notes-strip-first',
    );
    await SectionFoldersStore.add(first);
    await SectionFoldersStore.add(second);
    await SectionFoldersStore.add(child);
    addTearDown(() async {
      await SectionFoldersStore.remove(child.id);
      await SectionFoldersStore.remove(first.id);
      await SectionFoldersStore.remove(second.id);
    });

    await SectionFoldersStore.moveFolder(first.id, 1);
    final List<String> order = (await SectionFoldersStore.all())
        .where((f) => f.id == first.id || f.id == second.id)
        .map((f) => f.id)
        .toList();
    expect(order, [second.id, first.id]);
    // A child is not a sibling: moving it down is a no-op.
    await SectionFoldersStore.moveFolder(child.id, 1);
    expect((await SectionFoldersStore.byId(child.id))?.parentId, first.id);
  });

  testWidgets('section item menu moves an item into a folder (§140)', (
    tester,
  ) async {
    const SectionFolder folder = SectionFolder(
      id: 'requests-menu-folder',
      section: 'requests',
      title: 'Menu folder',
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() => SectionFoldersStore.remove(folder.id));

    await tester.pumpWidget(
      wrap(
        const Scaffold(
          body: SectionFolderItemMenuButton(
            section: 'requests',
            label: 'Requests',
            itemId: '777',
          ),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('Organize item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Menu folder'));
    await env.settle(tester, animating: true);
    expect((await SectionFoldersStore.byId(folder.id))?.itemIds, ['777']);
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

  testWidgets('§200 wishlist folders organize wishlist items', (tester) async {
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    final int itemId = await repository.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Folder plushie',
        provider: 'Shop',
        price: 100,
        productFormat: ProductFormat.merch,
        serviceFormat: ServiceFormat.physical,
      ),
    );
    const SectionFolder folder = SectionFolder(
      id: 'wishlist-folder',
      section: 'wishlist',
      title: 'Gifts',
    );
    await SectionFoldersStore.add(folder);
    addTearDown(() async {
      await SectionFoldersStore.remove(folder.id);
      await repository.deleteService(itemId);
    });
    await SectionFoldersStore.assignItem(
      section: 'wishlist',
      itemId: '$itemId',
      folderId: folder.id,
      moveExisting: true,
    );

    // The Wishlist page itself carries the shared strip and
    // the per-item organize menu.
    await tester.pumpWidget(wrap(const WishlistPage()));
    await env.settle(tester, animating: true);
    expect(find.text('Folders'), findsOneWidget);
    expect(find.textContaining('Gifts'), findsWidgets);
    expect(find.text('Folder plushie'), findsOneWidget);
    expect(find.byTooltip('Organize item'), findsOneWidget);
    expect(find.byTooltip('Wishlist folders'), findsOneWidget);

    // Inside the folder the same item resolves and shows.
    await tester.pumpWidget(
      wrap(
        const SectionFoldersPage(
          section: 'wishlist',
          label: 'Gifts',
          parentId: 'wishlist-folder',
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.textContaining('Folder plushie'), findsOneWidget);
    expect(find.textContaining('Merch'), findsWidgets);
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

/// Builds clients against the fake server while the identity
/// keeps its real host (same pattern as published_test).
class _FakeHostClientFactory extends ClientFactory {
  _FakeHostClientFactory(this.fakeUrl);

  final String fakeUrl;

  @override
  Client create(ClientConfig config) => Client(
    identity: config.identity.copyWith(host: fakeUrl),
    traits: config.traits,
    storage: config.storage,
    onHeadersChanged: config.onHeadersChanged,
  );
}
