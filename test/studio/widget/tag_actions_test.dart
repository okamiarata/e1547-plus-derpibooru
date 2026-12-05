import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Round 25, agent F items 2 + 3: the tag info's "Add to
/// Characters" (pick an existing character or create a new one,
/// any type) and "Add to contact" (artist tag or character tag),
/// with a visible confirmation and never a silent no-op.
///
/// The dialogs take the tag + host directly, so no gallery
/// client is needed: everything is inserted straight into the
/// in-memory database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository characters;
  late ContactRepository contacts;
  late int lunaId;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    characters = CharacterRepository(database: env.sqlite);
    contacts = ContactRepository(database: env.sqlite);
    lunaId = await characters.insert(
      StudioCharacter(name: 'Luna', species: 'Mare'),
    );
    await contacts.insert(
      Contact(name: 'Juno', category: ContactCategory.partner),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

  // The opener needs a BuildContext: build it as a widget
  // instead of a closure over a context that does not exist yet.
  Widget wrapCharacterOpener() => wrap(
    Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => showAddTagToCharacterDialog(
              context,
              tag: 'luna_moon',
              host: 'https://derpibooru.org',
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );

  Widget wrapContactOpener() => wrap(
    Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => showAddTagToContactDialog(
              context,
              tag: 'junolobita',
              host: 'https://derpibooru.org',
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );

  Future<void> openDialog(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(page);
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Open'));
    await env.settle(tester, animating: true);
  }

  testWidgets('Add to Characters links the tag to an existing character', (
    tester,
  ) async {
    await openDialog(tester, wrapCharacterOpener());
    expect(find.text('Add "luna moon" to Characters'), findsOneWidget);
    await tester.tap(find.text('Luna'));
    await env.settle(tester, animating: true);
    expect(find.text('Linked "luna moon" to Luna.'), findsOneWidget);
    await tester.runAsync(() async {
      final StudioCharacter? saved = await characters.get(lunaId);
      expect(saved?.tags, contains('luna_moon'));
      expect(saved?.tagSource, 'derpibooru.org');
    });
  });

  testWidgets('Add to Characters creates a new character with the tag', (
    tester,
  ) async {
    await openDialog(tester, wrapCharacterOpener());
    await tester.tap(find.text('Create new character'));
    await env.settle(tester, animating: true);
    // The character editor opened with the tag's name prefilled.
    expect(find.text('New character'), findsOneWidget);
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);
    expect(
      find.text('Created luna moon and linked "luna moon".'),
      findsOneWidget,
    );
    await tester.runAsync(() async {
      final List<StudioCharacter> all = await characters.all();
      final StudioCharacter created = all.firstWhere(
        (character) => character.name == 'luna moon',
      );
      expect(created.tags, contains('luna_moon'));
      expect(created.tagSource, 'derpibooru.org');
    });
  });

  testWidgets('Add to contact links the tag as the artist tag', (tester) async {
    await openDialog(tester, wrapContactOpener());
    expect(find.text('Add "junolobita" to a contact'), findsOneWidget);
    await tester.tap(find.text('Juno'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Their artist tag'));
    await env.settle(tester, animating: true);
    expect(
      find.text('Linked "junolobita" as Juno\'s artist tag.'),
      findsOneWidget,
    );
    await tester.runAsync(() async {
      final List<Contact> all = await contacts.all();
      final Contact juno = all.firstWhere((contact) => contact.name == 'Juno');
      expect(juno.artistTag, 'junolobita');
      expect(juno.artistTagSource, 'derpibooru.org');
    });
  });

  testWidgets('Add to contact links the tag as a character tag', (
    tester,
  ) async {
    await openDialog(tester, wrapContactOpener());
    await tester.tap(find.text('Juno'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Their character tag'));
    await env.settle(tester, animating: true);
    expect(
      find.text('Linked "junolobita" to Juno as a character tag.'),
      findsOneWidget,
    );
    await tester.runAsync(() async {
      final List<Contact> all = await contacts.all();
      final Contact juno = all.firstWhere((contact) => contact.name == 'Juno');
      expect(
        juno.characterTags,
        contains(
          const ContactCharacterTag(
            tag: 'junolobita',
            source: 'derpibooru.org',
          ),
        ),
      );
    });
  });
}
