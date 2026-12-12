import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Round 25 manual works UI: the metadata editor (required-field
/// errors, requester shown only for the four kinds, depicted
/// characters add/search/create, publication-link resolve) and
/// the manual viewer (renders the manual data, edit + delete
/// present). No live reads: link resolution answers from a fake
/// Dio, depicted-character images are direct URLs. Written only
/// — the coordinator runs the suite (wave rule: no `flutter
/// test` from a wave-2 agent).
void main() {
  group('manual editor helpers', () {
    test('requester shows only for commission, artTrade, fanArt, ych', () {
      for (final PublishedWorkKind kind in PublishedWorkKind.values) {
        expect(
          manualKindShowsRequester(kind),
          kind != PublishedWorkKind.artwork,
          reason: 'kind $kind',
        );
      }
    });

    test('depicted characters show only for fanArt and ych', () {
      for (final PublishedWorkKind kind in PublishedWorkKind.values) {
        expect(
          manualKindShowsDepictedCharacters(kind),
          kind == PublishedWorkKind.fanArt || kind == PublishedWorkKind.ych,
          reason: 'kind $kind',
        );
      }
    });

    test('parseManualTags splits on commas and whitespace', () {
      expect(parseManualTags('oc, safe'), ['oc', 'safe']);
      expect(parseManualTags('oc safe  pony'), ['oc', 'safe', 'pony']);
      expect(parseManualTags(' oc,, safe ,oc '), ['oc', 'safe']);
      expect(parseManualTags(''), isEmpty);
    });
  });

  group('manual editor and viewer', () {
    late TestEnvironment env;
    late AppStorage storage;
    late StudioRepository repository;
    late ContactRepository contacts;
    late RouterDrawerController drawerController;
    late Directory supportDir;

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
      contacts = ContactRepository(database: env.sqlite);
      drawerController = RouterDrawerController(
        destinations: rootDestintations,
      );
      supportDir = await Directory.systemTemp.createTemp('manual-editor');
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
      await env.dispose();
      await supportDir.delete(recursive: true);
    });

    setUp(() async {
      // The image cache persists across tests in this file: a
      // previous test's in-flight avatar load (e.g. a dead
      // example.com URL) must not poison a later test.
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      for (final ManualPublishedWork entry
          in await repository.allManualPublished()) {
        await repository.deleteManualPublished(entry.id!);
      }
      for (final DepictedCharacter character
          in await repository.allDepictedCharacters()) {
        await repository.deleteDepictedCharacter(character.id!);
      }
      for (final Contact contact in await contacts.all()) {
        await contacts.delete(contact.id!);
      }
    });

    Widget wrapEditor({
      ManualPublishedWork? existing,
      ManualWorkPendingSource? source,
      PublishedWorkKind? initialKind,
      PublicationLinkResolver? linkResolver,
    }) => env.app(
      Material(
        child: ManualWorkEditorPage(
          repository: repository,
          existing: existing,
          source: source,
          initialKind: initialKind,
          linkResolver: linkResolver,
        ),
      ),
      providers: [
        ChangeNotifierProvider<RouterDrawerController>.value(
          value: drawerController,
        ),
        Provider<AppStorage>.value(value: storage),
      ],
    );

    Widget wrapViewer(
      ManualPublishedWork entry, {
      PublicationLinkResolver? linkResolver,
    }) => env.app(
      Material(
        child: ManualWorkViewerPage(
          entry: entry,
          repository: repository,
          linkResolver: linkResolver,
        ),
      ),
      providers: [
        ChangeNotifierProvider<RouterDrawerController>.value(
          value: drawerController,
        ),
        Provider<AppStorage>.value(value: storage),
      ],
    );

    /// Waits until [isSettled] is true (or the rounds run out):
    /// local-store reads do not go through `env.settle`'s HTTP
    /// tracking, so a pump-until-finder loop is needed (the
    /// `settleSections` pattern in published_test.dart).
    Future<void> pumpUntil(
      WidgetTester tester,
      bool Function() isSettled,
    ) async {
      await tester.runAsync(() async {
        for (int i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (isSettled()) break;
        }
      });
      await tester.pump();
    }

    Future<void> enterField(
      WidgetTester tester,
      String label,
      String text,
    ) async {
      final Finder field = find.widgetWithText(TextFormField, label);
      // ensureVisible only starts the scroll animation: settle
      // before typing, or the keystrokes land on the wrong field.
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, text);
      await tester.pump();
    }

    Future<void> fillRequired(
      WidgetTester tester, {
      String title = 'Owo work',
      String tags = 'oc, safe',
      String description = 'A test work.',
    }) async {
      await enterField(tester, 'Title *', title);
      await enterField(tester, 'Tags *', tags);
      await enterField(tester, 'Description *', description);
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

    // The source carries the kind the add dialog already
    // collected: in production the dialog asks the user for
    // the kind first and hands that kind to the editor as
    // both the source kind and the initial kind, so the two
    // must agree — the editor prefers the source kind over
    // the initial kind, and a mismatched pair hides the
    // kind-gated sections.
    ManualWorkPendingSource localSource(PublishedWorkKind kind) =>
        ManualWorkPendingSource.localFile(
          localFile: 'missing.png',
          titleSuggestion: '',
          kind: kind,
        );

    testWidgets('empty required fields show errors', (tester) async {
      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.artwork),
          initialKind: PublishedWorkKind.artwork,
        ),
      );
      await env.settle(tester, animating: true);

      await tester.tap(find.byTooltip('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Title is required.'), findsOneWidget);
      expect(find.text('Add at least one tag.'), findsOneWidget);
      expect(find.text('Description is required.'), findsOneWidget);
      expect(
        await tester.runAsync(() => repository.allManualPublished()),
        isEmpty,
      );
    });

    testWidgets('requester shows only for the four kinds', (tester) async {
      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.artwork),
          initialKind: PublishedWorkKind.artwork,
        ),
      );
      await env.settle(tester, animating: true);
      expect(find.text('Requested by', skipOffstage: false), findsNothing);
      expect(
        find.text('Depicted characters', skipOffstage: false),
        findsNothing,
      );

      // Re-pumping the same widget type reuses the page's State
      // (its late _kind stays artwork), so reset the tree
      // between kinds.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.commission),
          initialKind: PublishedWorkKind.commission,
        ),
      );
      await env.settle(tester, animating: true);
      expect(find.text('Requested by', skipOffstage: false), findsOneWidget);
      expect(
        find.text('Depicted characters', skipOffstage: false),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.fanArt),
          initialKind: PublishedWorkKind.fanArt,
        ),
      );
      await env.settle(tester, animating: true);
      expect(find.text('Requested by', skipOffstage: false), findsOneWidget);
      expect(
        find.text('Depicted characters', skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('depicted characters add from saved and create new', (
      tester,
    ) async {
      await tester.runAsync(
        () => repository.insertDepictedCharacter(
          DepictedCharacter(
            name: 'Luna',
            franchise: 'My Little Pony',
            image: const CharacterImage(
              kind: 'url',
              path: 'https://example.com/luna.png',
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.fanArt),
          initialKind: PublishedWorkKind.fanArt,
        ),
      );
      await env.settle(tester, animating: true);

      // Add from saved: search surfaces the seeded character.
      // The button sits below the fold: scroll it into view
      // first (ensureVisible only starts the scroll animation).
      await tester.ensureVisible(find.text('Add from saved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add from saved'));
      await tester.pumpAndSettle();
      await pumpUntil(tester, () => find.text('Luna').evaluate().isNotEmpty);
      expect(find.text('Luna'), findsOneWidget);
      await tester.tap(find.text('Luna'));
      await tester.pumpAndSettle();
      expect(find.text('My Little Pony • Fan art'), findsOneWidget);

      // Create new inline: name + franchise + a direct image URL.
      await tester.ensureVisible(find.text('Create new'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create new'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name *'), 'Nova');
      await tester.enterText(
        find.widgetWithText(TextField, 'Franchise'),
        'Beastars',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Image or post URL'),
        'https://example.com/nova.png',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await pumpUntil(tester, () => find.text('Nova').evaluate().isNotEmpty);
      expect(find.text('Beastars • Fan art'), findsOneWidget);

      // Saving the work stores the entry and both links.
      await fillRequired(tester);
      await tester.tap(find.byTooltip('Save'));
      await env.settle(tester, animating: true);
      await tester.runAsync(() async {
        final List<ManualPublishedWork> manual = await repository
            .allManualPublished();
        expect(manual.length, 1);
        final List<DepictedCharacter> linked = await repository
            .depictedCharactersForManual(manual.single.id!);
        expect(linked.map((character) => character.name), ['Luna', 'Nova']);
        // The created character is saved and reusable on its own.
        final List<DepictedCharacter> saved = await repository
            .allDepictedCharacters(query: 'Nova');
        expect(saved.length, 1);
        expect(saved.single.franchise, 'Beastars');
      });
    });

    testWidgets('create depicted without an image shows an error', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.fanArt),
          initialKind: PublishedWorkKind.fanArt,
        ),
      );
      await env.settle(tester, animating: true);

      await tester.ensureVisible(find.text('Create new'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create new'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name *'),
        'NoImage',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Add an image for the character.'), findsOneWidget);
      expect(
        await tester.runAsync(() => repository.allDepictedCharacters()),
        isEmpty,
      );
    });

    testWidgets('depicted character image pick stores the file', (
      tester,
    ) async {
      final _FakeFilePicker picker = _FakeFilePicker([
        PlatformFile(
          name: 'depicted.png',
          size: pngBytes.length,
          bytes: pngBytes,
        ),
      ]);
      FilePicker.platform = picker;

      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.fanArt),
          initialKind: PublishedWorkKind.fanArt,
        ),
      );
      await env.settle(tester, animating: true);

      await tester.ensureVisible(find.text('Create new'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create new'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name *'), 'Pick');
      await tester.enterText(
        find.widgetWithText(TextField, 'Franchise'),
        'Beastars',
      );
      await tester.ensureVisible(find.text('Pick a file'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pick a file'));
      // The bytes store is real file I/O: wait until the tile
      // renders instead of trusting one settle.
      await tester.runAsync(() async {
        for (int i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (find.textContaining('depicted.png').evaluate().isNotEmpty) {
            break;
          }
        }
      });
      await tester.pump();

      // The pick routes through the system Files UI (custom
      // type with the shared image extensions), not the Gallery
      // app's FileType.image path.
      expect(picker.withDataRequested, isTrue);
      expect(picker.typeRequested, FileType.custom);
      expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
      expect(find.textContaining('depicted.png'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Beastars • Fan art'), findsOneWidget);
      await tester.runAsync(() async {
        final List<DepictedCharacter> saved = await repository
            .allDepictedCharacters(query: 'Pick');
        expect(saved.length, 1);
        expect(saved.single.image.isLocal, isTrue);
        final File? stored = await repository.localManualFile(
          saved.single.image.path,
        );
        expect(stored, isNotNull);
        expect(await stored!.readAsBytes(), pngBytes);
      });
    });

    testWidgets('depicted character picker failure shows an error', (
      tester,
    ) async {
      final _FakeFilePicker picker = _FakeFilePicker([])
        ..errorToThrow = Exception('no app to handle the pick');
      FilePicker.platform = picker;

      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.fanArt),
          initialKind: PublishedWorkKind.fanArt,
        ),
      );
      await env.settle(tester, animating: true);

      await tester.ensureVisible(find.text('Create new'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create new'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name *'), 'Pick');
      await tester.ensureVisible(find.text('Pick a file'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pick a file'));
      await tester.pumpAndSettle();

      // The dialog stays open with a visible error instead of
      // silently dropping the failed pick.
      expect(find.textContaining('Could not pick a file:'), findsOneWidget);
      expect(picker.typeRequested, FileType.custom);
      expect(
        await tester.runAsync(() => repository.allDepictedCharacters()),
        isEmpty,
      );
    });

    testWidgets('publication link resolves; a bad link shows an error', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.artwork),
          initialKind: PublishedWorkKind.artwork,
          linkResolver: fakeResolver(),
        ),
      );
      await env.settle(tester, animating: true);

      final Finder linkField = find.widgetWithText(TextField, 'Post URL');
      await tester.ensureVisible(linkField);
      await tester.pumpAndSettle();
      await tester.enterText(
        linkField,
        'https://derpibooru.org/images/3942193',
      );
      await tester.tap(find.text('Add link'));
      await pumpUntil(
        tester,
        () => find
            .text('https://derpibooru.org/images/3942193')
            .evaluate()
            .isNotEmpty,
      );
      expect(
        find.text('https://derpibooru.org/images/3942193'),
        findsOneWidget,
      );

      await tester.enterText(linkField, 'https://example.com/some-post');
      await tester.tap(find.text('Add link'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not a post link'), findsOneWidget);
      // The dead link is never stored.
      await fillRequired(tester);
      await tester.tap(find.byTooltip('Save'));
      await env.settle(tester, animating: true);
      await tester.runAsync(() async {
        final List<ManualPublishedWork> manual = await repository
            .allManualPublished();
        expect(manual.length, 1);
        expect(manual.single.publicationLinks, [
          'https://derpibooru.org/images/3942193',
        ]);
      });
    });

    testWidgets('viewer renders manual data with edit and delete', (
      tester,
    ) async {
      final int characterId = (await tester.runAsync(
        () => repository.insertDepictedCharacter(
          DepictedCharacter(
            name: 'Luna',
            franchise: 'My Little Pony',
            image: const CharacterImage(
              kind: 'url',
              path: 'https://example.com/luna.png',
            ),
          ),
        ),
      ))!;
      final int entryId = (await tester.runAsync(
        () => repository.insertManualPublished(
          ManualPublishedWork(
            kind: PublishedWorkKind.fanArt,
            title: 'Luna owo',
            tags: const ['oc', 'safe'],
            description: 'Luna under the stars.',
            thumbnailUrl: 'https://example.com/thumb.jpg',
            publicationLinks: const ['https://derpibooru.org/images/3942193'],
          ),
        ),
      ))!;
      await tester.runAsync(
        () => repository.setDepictedCharactersForManual(entryId, [characterId]),
      );
      final ManualPublishedWork? stored = await tester
          .runAsync<ManualPublishedWork?>(
            () => repository.getManualPublished(entryId),
          );
      final ManualPublishedWork entry = stored!;

      await tester.pumpWidget(wrapViewer(entry, linkResolver: fakeResolver()));
      await pumpUntil(tester, () => find.text('Luna').evaluate().isNotEmpty);

      expect(find.text('Luna owo'), findsWidgets);
      expect(find.text('oc'), findsOneWidget);
      expect(find.text('safe'), findsOneWidget);
      expect(find.text('Luna under the stars.'), findsOneWidget);
      expect(find.text('Luna'), findsOneWidget);
      expect(find.text('My Little Pony'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(
        find.text('https://derpibooru.org/images/3942193'),
        findsOneWidget,
      );

      // Edit opens the metadata editor for this entry.
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit work'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Title *'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('edit work offers folders of its own section (§147)', (
      tester,
    ) async {
      const SectionFolder artworksFolder = SectionFolder(
        id: 'artworks-edit-folder',
        section: 'artworks',
        title: 'Artworks folder',
      );
      const SectionFolder commissionsFolder = SectionFolder(
        id: 'commissions-edit-folder',
        section: 'commissions',
        title: 'Commissions folder',
      );
      await tester.runAsync(() async {
        await SectionFoldersStore.add(artworksFolder);
        await SectionFoldersStore.add(commissionsFolder);
      });
      addTearDown(() async {
        await SectionFoldersStore.remove(artworksFolder.id);
        await SectionFoldersStore.remove(commissionsFolder.id);
      });
      final int entryId = (await tester.runAsync(
        () => repository.insertManualPublished(
          ManualPublishedWork(
            title: 'Chamito',
            tags: const ['oc'],
            description: 'A work.',
          ),
        ),
      ))!;
      final ManualPublishedWork entry = (await tester
          .runAsync<ManualPublishedWork?>(
            () => repository.getManualPublished(entryId),
          ))!;
      await tester.pumpWidget(wrapEditor(existing: entry));
      await pumpUntil(
        tester,
        () => find.text('Folder (Artwork)').evaluate().isNotEmpty,
      );
      await tester.ensureVisible(find.text('Folder (Artwork)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not in a folder'));
      await tester.pumpAndSettle();
      expect(find.text('Artworks folder'), findsOneWidget);
      expect(find.text('Commissions folder'), findsNothing);
      await tester.tap(find.text('Artworks folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save'));
      await pumpUntil(tester, () => find.text('Edit work').evaluate().isEmpty);
      await tester.runAsync(() async {
        expect((await SectionFoldersStore.byId(artworksFolder.id))?.itemIds, [
          '$entryId',
        ]);
        expect(
          (await SectionFoldersStore.byId(commissionsFolder.id))?.itemIds,
          isEmpty,
        );
      });
    });

    testWidgets('manual tile ⋮ below has Comics options (§147)', (
      tester,
    ) async {
      final int entryId = (await tester.runAsync(
        () => repository.insertManualPublished(
          ManualPublishedWork(
            title: 'Chamito',
            tags: const ['oc'],
            description: 'A work.',
          ),
        ),
      ))!;
      const SectionFolder folder = SectionFolder(
        id: 'artworks-tile-folder',
        section: 'artworks',
        title: 'Tile folder',
      );
      await tester.runAsync(() async {
        await SectionFoldersStore.add(folder);
        await SectionFoldersStore.assignItems(
          section: 'artworks',
          itemIds: ['$entryId', 'other-item'],
          folderId: folder.id,
        );
      });
      addTearDown(() => SectionFoldersStore.remove(folder.id));
      final ManualPublishedWork entry = (await tester
          .runAsync<ManualPublishedWork?>(
            () => repository.getManualPublished(entryId),
          ))!;
      await tester.pumpWidget(
        env.app(
          Material(
            child: SizedBox(
              width: 220,
              height: 220,
              child: ManualPublishedTile(entry: entry, repository: repository),
            ),
          ),
          providers: [
            ChangeNotifierProvider<RouterDrawerController>.value(
              value: drawerController,
            ),
            Provider<AppStorage>.value(value: storage),
          ],
        ),
      );
      await pumpUntil(
        tester,
        () => find.byTooltip('Organize item').evaluate().isNotEmpty,
      );
      // §154: the ⋮ below must be visibly white on its dark
      // ground, not the default icon color that vanished
      // against the caption on the phone.
      final Icon organizeIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byTooltip('Organize item'),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      expect(organizeIcon.color, Colors.white);
      await tester.tap(find.byTooltip('Organize item'));
      await tester.pumpAndSettle();
      expect(find.text('Creator details / category'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Move up'), findsOneWidget);
      expect(find.text('Move down'), findsOneWidget);
      expect(find.text('Move to…'), findsOneWidget);
      expect(find.text('Remove from folder'), findsOneWidget);
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Chamito renamed');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        expect(
          (await repository.getManualPublished(entryId))?.title,
          'Chamito renamed',
        );
      });
      await tester.tap(find.byTooltip('Organize item'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move down'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        expect((await SectionFoldersStore.byId(folder.id))?.itemIds, [
          'other-item',
          '$entryId',
        ]);
      });
    });

    testWidgets('requester contact picker stores the contact', (tester) async {
      final int contactId = (await tester.runAsync(
        () => contacts.insert(
          Contact(name: 'Juno', category: ContactCategory.partner),
        ),
      ))!;
      expect(contactId, isNotNull);
      await tester.pumpWidget(
        wrapEditor(
          source: localSource(PublishedWorkKind.commission),
          initialKind: PublishedWorkKind.commission,
        ),
      );
      await env.settle(tester, animating: true);

      await tester.ensureVisible(find.text('Pick a contact'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pick a contact'));
      await pumpUntil(tester, () => find.text('Juno').evaluate().isNotEmpty);
      await tester.tap(find.text('Juno'));
      await tester.pumpAndSettle();

      await fillRequired(tester);
      await tester.tap(find.byTooltip('Save'));
      await env.settle(tester, animating: true);
      await tester.runAsync(() async {
        final List<ManualPublishedWork> manual = await repository
            .allManualPublished();
        expect(manual.length, 1);
        expect(manual.single.requesterContactId, contactId);
        expect(manual.single.requesterName, isNull);
      });
    });
  });
}

/// A 1x1 PNG, the bytes a bytes-only pick from Android would
/// carry (same image as the references tests store).
final Uint8List pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
  'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
);

/// A [FilePicker] that returns a fixed list of files, recording
/// whether the caller asked for the bytes (withData) — the bit
/// that matters on Android content URIs — and which type and
/// extensions the pick asked for: the studio pickers must ask
/// for the custom image type (system Files UI), not
/// [FileType.image] (Gallery app). An optional [errorToThrow]
/// makes the pick fail, so a failure can surface visibly.
class _FakeFilePicker extends FilePicker {
  _FakeFilePicker(this.files);

  final List<PlatformFile> files;

  bool? withDataRequested;

  FileType? typeRequested;

  List<String>? allowedExtensionsRequested;

  Exception? errorToThrow;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    withDataRequested = withData;
    typeRequested = type;
    allowedExtensionsRequested = allowedExtensions;
    if (errorToThrow != null) throw errorToThrow!;
    return FilePickerResult(files);
  }
}
