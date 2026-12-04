import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Repository tests for the Contact List (`contacts` table,
/// schema v19) and its local image store. Uses an in-memory
/// database — the `onCreate` migration runs the v19 SQL, so
/// this also proves the table exists on a fresh install.
void main() {
  group('ContactRepository', () {
    late AppDatabase database;
    late ContactRepository contacts;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      contacts = ContactRepository(database: database);
    });

    tearDown(() => database.close());

    test(
      'insert / all / update / delete round-trips several methods',
      () async {
        final int id = await contacts.insert(
          Contact(
            name: 'Juno',
            methods: const [
              ContactMethodEntry(
                type: ContactMethod.social,
                network: 'Telegram',
                value: '@junolobita',
              ),
              ContactMethodEntry(
                type: ContactMethod.social,
                network: 'Instagram',
                value: 'https://instagram.com/junolobita',
              ),
              ContactMethodEntry(
                type: ContactMethod.email,
                value: 'juno@example.com',
              ),
              ContactMethodEntry(
                type: ContactMethod.phone,
                value: '+52 55 1234 5678',
              ),
            ],
            category: ContactCategory.partner,
          ),
        );
        expect(id, isNotNull);

        final List<Contact> all = await contacts.all();
        expect(all.length, 1);
        final Contact saved = all.single;
        expect(saved.name, 'Juno');
        expect(saved.methods.length, 4);
        expect(saved.methods[0].type, ContactMethod.social);
        expect(saved.methods[0].network, 'Telegram');
        expect(saved.methods[0].value, '@junolobita');
        expect(saved.methods[0].display, '@junolobita');
        expect(saved.methods[0].displayWithNetwork, 'Telegram • @junolobita');
        expect(saved.methods[0].profileUrl, 'https://t.me/junolobita');
        expect(saved.methods[1].isUrl, isTrue);
        expect(saved.methods[1].profileUrl, isNull);
        expect(saved.methods[2].type, ContactMethod.email);
        expect(saved.methods[3].type, ContactMethod.phone);
        expect(saved.category, ContactCategory.partner);
        expect(saved.categoryLabel, 'Partner');
        expect(saved.methodsSummary, 'Telegram • @junolobita · +3 more');

        await contacts.update(
          saved.copyWith(
            methods: const [
              ContactMethodEntry(
                type: ContactMethod.email,
                value: 'juno@example.com',
              ),
            ],
            category: ContactCategory.friend,
          ),
        );
        final Contact updated = (await contacts.all()).single;
        expect(updated.methods.length, 1);
        expect(updated.methods.single.type, ContactMethod.email);
        expect(updated.category, ContactCategory.friend);

        await contacts.delete(id);
        expect(await contacts.all(), isEmpty);
      },
    );

    test('a custom category keeps its label', () async {
      await contacts.insert(
        Contact(
          name: 'Roomie',
          methods: const [
            ContactMethodEntry(
              type: ContactMethod.phone,
              value: '+52 55 1234 5678',
            ),
          ],
          category: ContactCategory.custom,
          customLabel: 'Roommate',
        ),
      );
      final Contact saved = (await contacts.all()).single;
      expect(saved.category, ContactCategory.custom);
      expect(saved.customLabel, 'Roommate');
      expect(saved.categoryLabel, 'Roommate');
    });

    test('a custom category without a label falls back to Custom', () {
      final Contact contact = Contact(
        name: 'Mystery',
        methods: const [
          ContactMethodEntry(type: ContactMethod.social, value: 'x'),
        ],
        category: ContactCategory.custom,
      );
      expect(contact.categoryLabel, 'Custom');
    });

    test('handles show with @ and links show as-is', () {
      const ContactMethodEntry handle = ContactMethodEntry(
        type: ContactMethod.social,
        network: 'Discord',
        value: 'junolobita',
      );
      expect(handle.display, '@junolobita');
      expect(handle.profileUrl, isNull);
      const ContactMethodEntry alreadyAt = ContactMethodEntry(
        type: ContactMethod.social,
        network: 'Telegram',
        value: '@@junolobita',
      );
      expect(alreadyAt.display, '@junolobita');
      const ContactMethodEntry link = ContactMethodEntry(
        type: ContactMethod.social,
        value: 'https://example.com/juno',
      );
      expect(link.display, 'https://example.com/juno');
    });

    test('unknown method and category names read as social / friend', () {
      final Contact contact = Contact.fromRow(const {
        'id': 1,
        'name': 'Old',
        'methods':
            '[{"type":"pigeon","network":null,"value":"coo"},'
            '{"type":"email","network":null,"value":"a@b.c"}]',
        'image': null,
        'category': 'nemesis',
        'custom_label': null,
        'created_at': '2026-12-03T00:00:00.000',
      });
      expect(contact.methods.length, 2);
      expect(contact.methods[0].type, ContactMethod.social);
      expect(contact.methods[1].type, ContactMethod.email);
      expect(contact.category, ContactCategory.friend);
    });

    test('unreadable methods JSON reads as no methods', () {
      final Contact contact = Contact.fromRow(const {
        'id': 1,
        'name': 'Broken',
        'methods': 'not json at all',
        'image': null,
        'category': 'friend',
        'custom_label': null,
        'created_at': '2026-12-03T00:00:00.000',
      });
      expect(contact.methods, isEmpty);
    });

    test('an image URL round-trips', () async {
      await contacts.insert(
        Contact(
          name: 'Pic',
          methods: const [
            ContactMethodEntry(type: ContactMethod.social, value: 'pic'),
          ],
          image: CharacterImage.url('https://example.com/pic.png'),
        ),
      );
      final Contact saved = (await contacts.all()).single;
      expect(saved.image, isNotNull);
      expect(saved.image!.isLocal, isFalse);
      expect(saved.image!.path, 'https://example.com/pic.png');
    });

    test('updating without an id throws', () async {
      expect(
        contacts.update(
          Contact(
            name: 'Nobody',
            methods: const [
              ContactMethodEntry(
                type: ContactMethod.email,
                value: 'x@example.com',
              ),
            ],
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('contacts migration (v19)', () {
    late AppDatabase database;
    late ContactRepository contacts;
    late UsefulPagesRepository pages;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      contacts = ContactRepository(database: database);
      pages = UsefulPagesRepository(database: database);
    });

    tearDown(() => database.close());

    test('the table exists on a fresh install', () async {
      final List<QueryRow> rows = await database
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name = 'contacts'",
          )
          .get();
      expect(rows, hasLength(1));
    });

    test('re-running the v19 statement leaves existing data alone', () async {
      // A useful page and a contact saved before the "upgrade".
      await pages.insert(
        UsefulPage(title: 'WikiFur', url: 'https://en.wikifur.com'),
      );
      await contacts.insert(
        Contact(
          name: 'Juno',
          methods: const [
            ContactMethodEntry(type: ContactMethod.social, value: '@juno'),
          ],
        ),
      );
      expect((await pages.all()).length, 1);
      expect((await contacts.all()).length, 1);

      // The exact statement `onUpgrade` runs for from < 19.
      await database.customStatement(contactsTableV19Sql);

      expect((await pages.all()).single.title, 'WikiFur');
      expect((await contacts.all()).single.name, 'Juno');
    });
  });

  group('ContactRepository local images', () {
    late AppDatabase sqlite;
    late ContactRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('contacts');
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

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = ContactRepository(database: sqlite);
    });

    tearDown(() async {
      await sqlite.close();
    });

    tearDownAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      await supportDir.delete(recursive: true);
    });

    test('bytes: stores the bytes and reads them back', () async {
      final Uint8List bytes = Uint8List.fromList([1, 2, 3, 4, 5]);
      final String stored = await repository.storeLocalImageBytes(
        bytes,
        'from photos.png',
      );
      expect(stored, contains('from_photos.png'));
      final File? file = await repository.localImageFile(stored);
      expect(file, isNotNull);
      expect(await file!.readAsBytes(), bytes);
    });

    test('deleting the contact deletes its local image', () async {
      final String stored = await repository.storeLocalImageBytes(
        Uint8List.fromList([9, 9, 9]),
        'avatar.png',
      );
      final int id = await repository.insert(
        Contact(
          name: 'Pic',
          methods: const [
            ContactMethodEntry(type: ContactMethod.social, value: 'pic'),
          ],
          image: CharacterImage.local(stored),
        ),
      );
      expect(await repository.localImageFile(stored), isNotNull);
      await repository.delete(id);
      expect(await repository.localImageFile(stored), isNull);
    });

    test('replacing the image deletes the old local file', () async {
      final String first = await repository.storeLocalImageBytes(
        Uint8List.fromList([1]),
        'first.png',
      );
      final String second = await repository.storeLocalImageBytes(
        Uint8List.fromList([2]),
        'second.png',
      );
      final int id = await repository.insert(
        Contact(
          name: 'Pic',
          methods: const [
            ContactMethodEntry(type: ContactMethod.social, value: 'pic'),
          ],
          image: CharacterImage.local(first),
        ),
      );
      final Contact saved = (await repository.all()).single;
      await repository.update(
        saved.copyWith(image: CharacterImage.local(second)),
      );
      expect(await repository.localImageFile(first), isNull);
      expect(await repository.localImageFile(second), isNotNull);
      await repository.delete(id);
    });
  });

  group('linkedCharacters', () {
    late AppDatabase database;
    late ContactRepository contacts;
    late CharacterRepository characters;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      contacts = ContactRepository(database: database);
      characters = CharacterRepository(database: database);
    });

    tearDown(() => database.close());

    test(
      'linked characters save, load and come back in gallery order',
      () async {
        final int okamiId = await characters.insert(
          StudioCharacter(name: 'Okami Arata', type: CharacterType.fursona),
        );
        final int junoId = await characters.insert(
          StudioCharacter(name: 'Juno', type: CharacterType.fursona),
        );
        final int id = await contacts.insert(
          Contact(
            name: 'Juno',
            methods: const [
              ContactMethodEntry(type: ContactMethod.social, value: '@juno'),
            ],
            characterIds: [junoId, okamiId],
          ),
        );
        final Contact saved = (await contacts.get(id))!;
        expect(saved.characterIds, [junoId, okamiId]);
        // Gallery order (updated_at DESC — Juno was inserted last,
        // so first), regardless of the link order.
        final List<StudioCharacter> linked = await contacts.linkedCharacters(
          saved,
        );
        expect(linked.map((character) => character.name), [
          'Juno',
          'Okami Arata',
        ]);
      },
    );

    test('ids with no character anymore are skipped', () async {
      final int junoId = await characters.insert(StudioCharacter(name: 'Juno'));
      final int id = await contacts.insert(
        Contact(
          name: 'Juno',
          methods: const [
            ContactMethodEntry(type: ContactMethod.social, value: '@juno'),
          ],
          characterIds: [junoId, 9999],
        ),
      );
      final Contact saved = (await contacts.get(id))!;
      final List<StudioCharacter> linked = await contacts.linkedCharacters(
        saved,
      );
      expect(linked.map((character) => character.id), [junoId]);
    });

    test('no linked characters reads as an empty list', () async {
      final int id = await contacts.insert(
        Contact(
          name: 'Solo',
          methods: const [
            ContactMethodEntry(type: ContactMethod.social, value: 'solo'),
          ],
        ),
      );
      final Contact saved = (await contacts.get(id))!;
      expect(await contacts.linkedCharacters(saved), isEmpty);
    });
  });
}
