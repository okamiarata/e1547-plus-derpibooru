import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The work editor's requester contact + character (schema v20):
/// picking a contact stores its id next to the display name,
/// a free-typed name stores no id, the contact's linked
/// characters are quick picks, Fan Art / YCH works cannot save
/// without a character (other kinds can), and the detail shows
/// the assigned character (gallery → its detail, source tag →
/// the tag + source).
///
/// No live reads: the source-character search answers from a
/// canned function, images never load (the harness'
/// NoImageCacheManager).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late ContactRepository contacts;
  late CharacterRepository characters;
  late int okamiId;
  late int lunaId;
  late int junoId;
  late int miloId;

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
    characters = CharacterRepository(database: env.sqlite);
    okamiId = await characters.insert(
      StudioCharacter(name: 'Okami', species: 'Wolf'),
    );
    lunaId = await characters.insert(
      StudioCharacter(name: 'Luna', species: 'Mare'),
    );
    junoId = await contacts.insert(
      Contact(
        name: 'Juno',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.social,
            network: 'Telegram',
            value: '@junolobita',
          ),
        ],
        characterIds: [okamiId],
        category: ContactCategory.partner,
      ),
    );
    miloId = await contacts.insert(
      Contact(
        name: 'Milo',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.social,
            network: 'Discord',
            value: '@milo',
          ),
        ],
      ),
    );
  });

  Future<List<Tag>> fakeSourceSearch({
    required String query,
    required SourceCharacterHost host,
  }) async => const [
    Tag(id: 1, name: 'twilight sparkle', count: 123, category: 4),
    Tag(id: 2, name: 'twilight sparkle (mlp)', count: 12, category: 4),
  ];

  Widget wrapEditor({
    StudioWork? work,
    Future<List<Tag>> Function({
      required String query,
      required SourceCharacterHost host,
    })?
    search,
  }) => env.app(
    WorkEditorPage(work: work, sourceCharacterSearch: search),
    providers: [Provider<AppStorage>.value(value: storage)],
  );

  Widget wrapDetail(int workId) => env.app(
    WorkDetailPage(workId: workId),
    providers: [Provider<AppStorage>.value(value: storage)],
  );

  /// A tall surface (800×3200) so the whole editor / detail form
  /// builds at once: the editor has several Scrollables (the
  /// TypeAheadField's internals among them), so scrollUntilVisible
  /// cannot name its body scrollable, and the ListView only builds
  /// children near the viewport. Reset in tearDown.
  void tallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> pumpEditor(
    WidgetTester tester, {
    StudioWork? work,
    Future<List<Tag>> Function({
      required String query,
      required SourceCharacterHost host,
    })?
    search,
  }) async {
    tallSurface(tester);
    await tester.pumpWidget(wrapEditor(work: work, search: search));
    await env.settle(tester, animating: true);
  }

  Future<void> pumpDetail(WidgetTester tester, int workId) async {
    tallSurface(tester);
    await tester.pumpWidget(wrapDetail(workId));
    await env.settle(tester, animating: true);
  }

  Finder field(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(TextField));

  Future<void> fillTitle(WidgetTester tester, String title) async {
    await tester.enterText(field('Title *'), title);
    await env.settle(tester, animating: true);
  }

  Future<void> saveWork(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Save work'));
    await env.settle(tester, animating: true);
  }

  /// Picks a type from the Type dropdown ('YCH', 'Other
  /// (custom)', ...).
  Future<void> pickType(WidgetTester tester, String label) async {
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await env.settle(tester, animating: true);
    await tester.tap(find.text(label));
    await env.settle(tester, animating: true);
  }

  Future<void> pickContact(WidgetTester tester, String name) async {
    await tester.tap(find.byTooltip('Pick a contact'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text(name));
    await env.settle(tester, animating: true);
  }

  testWidgets('picking a contact persists its id + display name', (
    tester,
  ) async {
    await pumpEditor(tester);
    await fillTitle(tester, 'Portrait');
    await pickContact(tester, 'Juno');
    expect(find.text('Contact: Juno (Partner)'), findsOneWidget);
    await saveWork(tester);
    // Works accumulate in the shared database across tests, so
    // look the saved work up by title, never by total count.
    final StudioWork saved = (await repository.allWorks()).firstWhere(
      (work) => work.title == 'Portrait',
    );
    expect(saved.requester, 'Juno');
    expect(saved.requesterContactId, junoId);
  });

  testWidgets('a contact without linked characters offers the gallery', (
    tester,
  ) async {
    await pumpEditor(tester);
    await fillTitle(tester, 'Milo portrait');
    await pickContact(tester, 'Milo');
    expect(find.text('Contact: Milo (Friend)'), findsOneWidget);
    expect(find.text('From Milo:'), findsNothing);
    await saveWork(tester);
    final StudioWork saved = (await repository.allWorks()).firstWhere(
      (work) => work.title == 'Milo portrait',
    );
    expect(saved.requesterContactId, miloId);
  });

  testWidgets('a free-text requester still works with no contact id', (
    tester,
  ) async {
    await pumpEditor(tester);
    await fillTitle(tester, 'Sketch');
    await tester.enterText(field('Requested by'), 'Somebody');
    await env.settle(tester, animating: true);
    await saveWork(tester);
    final StudioWork saved = (await repository.allWorks()).firstWhere(
      (work) => work.title == 'Sketch',
    );
    expect(saved.requester, 'Somebody');
    expect(saved.requesterContactId, isNull);
  });

  testWidgets('editing the name after picking a contact unlinks it', (
    tester,
  ) async {
    await pumpEditor(tester);
    await fillTitle(tester, 'Portrait 2');
    await pickContact(tester, 'Juno');
    expect(find.text('Contact: Juno (Partner)'), findsOneWidget);
    await tester.enterText(field('Requested by'), 'Jun');
    await env.settle(tester, animating: true);
    expect(find.text('Contact: Juno (Partner)'), findsNothing);
    await saveWork(tester);
    final StudioWork saved = (await repository.allWorks()).firstWhere(
      (work) => work.title == 'Portrait 2',
    );
    expect(saved.requester, 'Jun');
    expect(saved.requesterContactId, isNull);
  });

  testWidgets('picking a linked character persists and shows on the detail', (
    tester,
  ) async {
    // Edit through the detail page: the editor opens on top of
    // it, so saving pops back to the detail (the editor is never
    // the root route — pumping a new page after a root pop
    // rebuilds the emptied Navigator and asserts).
    final int workId = await repository.insertWork(
      StudioWork(title: 'Juno portrait'),
    );
    await pumpDetail(tester, workId);
    await tester.tap(find.byTooltip('Edit work'));
    await env.settle(tester, animating: true);
    await pickContact(tester, 'Juno');
    await tester.tap(find.text('Okami'));
    await env.settle(tester, animating: true);
    await saveWork(tester);
    final StudioWork saved = (await repository.getWork(workId))!;
    expect(saved.characterId, okamiId);
    expect(saved.requesterContactId, junoId);
    // Back on the detail, refreshed: the character shows.
    expect(find.byType(WorkDetailPage), findsOneWidget);
    expect(find.text('Character'), findsOneWidget);
    await tester.tap(find.text('Okami'));
    await env.settle(tester, animating: true);
    expect(find.byType(CharacterDetailPage), findsOneWidget);
  });

  testWidgets('personal work without a character saves', (tester) async {
    await pumpEditor(tester);
    await fillTitle(tester, 'Personal sketch');
    await tester.tap(find.text('Personal work'));
    await env.settle(tester, animating: true);
    await saveWork(tester);
    final StudioWork saved = (await repository.allWorks()).firstWhere(
      (work) => work.title == 'Personal sketch',
    );
    expect(saved.characterId, isNull);
    expect(saved.hasCharacter, isFalse);
  });

  testWidgets('personal work can carry an optional gallery character', (
    tester,
  ) async {
    // Edit through the detail page (see the linked-character
    // test): the editor opens on top of it.
    final int workId = await repository.insertWork(
      StudioWork(title: 'Personal portrait', kind: StudioWorkKind.personal),
    );
    await pumpDetail(tester, workId);
    await tester.tap(find.byTooltip('Edit work'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Gallery'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Luna'));
    await env.settle(tester, animating: true);
    await saveWork(tester);
    final StudioWork saved = (await repository.getWork(workId))!;
    expect(saved.characterId, lunaId);
    expect(find.byType(WorkDetailPage), findsOneWidget);
    expect(find.text('Luna'), findsOneWidget);
  });

  testWidgets('a YCH work cannot save without a character', (tester) async {
    await pumpEditor(tester);
    await fillTitle(tester, 'YCH slot');
    await pickType(tester, 'YCH');
    // The section already says the character is required.
    expect(
      find.text('Fan Art and YCH works need a character — pick one below.'),
      findsOneWidget,
    );
    await saveWork(tester);
    // Still on the editor, with the save error.
    expect(find.byType(WorkEditorPage), findsOneWidget);
    expect(
      find.text(
        '• Fan Art and YCH works need a character — pick one before saving.',
      ),
      findsOneWidget,
    );
    expect(
      (await repository.allWorks()).where((work) => work.title == 'YCH slot'),
      isEmpty,
    );
    // Picking a character unblocks the save.
    await tester.tap(find.text('Gallery'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Okami'));
    await env.settle(tester, animating: true);
    await saveWork(tester);
    final StudioWork saved = (await repository.allWorks()).firstWhere(
      (work) => work.title == 'YCH slot',
    );
    expect(saved.requestType, 'YCH');
    expect(saved.characterId, okamiId);
  });

  testWidgets('a Fan Art work needs a character; a source tag counts', (
    tester,
  ) async {
    await pumpEditor(tester, search: fakeSourceSearch);
    await fillTitle(tester, 'Twilight fanart');
    await pickType(tester, 'Other (custom)');
    await tester.enterText(field('Custom type *'), 'Fan Art');
    await env.settle(tester, animating: true);
    await saveWork(tester);
    expect(find.byType(WorkEditorPage), findsOneWidget);
    expect(
      (await repository.allWorks()).where(
        (work) => work.title == 'Twilight fanart',
      ),
      isEmpty,
    );
    // A source character satisfies the requirement.
    await tester.tap(find.text('Search sources'));
    await env.settle(tester, animating: true);
    await tester.enterText(field('Character name'), 'twilight');
    await tester.tap(find.byTooltip('Search characters'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('twilight sparkle'));
    await env.settle(tester, animating: true);
    await saveWork(tester);
    final StudioWork saved = (await repository.allWorks()).firstWhere(
      (work) => work.title == 'Twilight fanart',
    );
    expect(saved.requestType, 'Fan Art');
    expect(saved.characterTag, 'twilight sparkle');
    expect(saved.characterSource, 'derpibooru');
  });

  testWidgets('the detail shows a source character (tag + source)', (
    tester,
  ) async {
    final int workId = await repository.insertWork(
      StudioWork(
        title: 'Twilight fanart',
        requestType: 'Fan Art',
        characterTag: 'twilight sparkle',
        characterSource: 'derpibooru',
      ),
    );
    await pumpDetail(tester, workId);
    expect(find.text('Character'), findsOneWidget);
    expect(find.text('twilight sparkle'), findsOneWidget);
    expect(find.text('on Derpibooru'), findsOneWidget);
  });

  testWidgets('a request without a character still saves', (tester) async {
    await pumpEditor(tester);
    await fillTitle(tester, 'Plain bust');
    await pickType(tester, 'Bust');
    await saveWork(tester);
    final StudioWork saved = (await repository.allWorks()).firstWhere(
      (work) => work.title == 'Plain bust',
    );
    expect(saved.requestType, 'Bust');
    expect(saved.hasCharacter, isFalse);
  });
}
