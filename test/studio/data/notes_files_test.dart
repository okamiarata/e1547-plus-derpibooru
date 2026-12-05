import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The notes image folder (round 25, agent G item 5):
/// `storeLocalNotesFile` / `storeLocalNotesFileBytes` copy into
/// `studio_notes/` with the same sanitizing + timestamped names
/// as the manual folder, `localNotesFile` reads them back, and a
/// missing name reads as null. The path-provider channel is
/// mocked to a temp dir, like the manual-folder tests in
/// `round22_test.dart`.
void main() {
  group('StudioRepository notes files', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('round25-notes');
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
      repository = StudioRepository(database: sqlite);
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

    test('a picked file stores and reads back', () async {
      final File source = File('${supportDir.path}/sketch.png');
      await source.writeAsBytes([1, 2, 3]);
      final String stored = await repository.storeLocalNotesFile(
        source,
        'sketch.png',
      );
      expect(stored.endsWith('_sketch.png'), isTrue);
      final File? read = await repository.localNotesFile(stored);
      expect(read, isNotNull);
      expect(await read!.readAsBytes(), [1, 2, 3]);
    });

    test('bytes store without a readable path', () async {
      final String stored = await repository.storeLocalNotesFileBytes(
        Uint8List.fromList([4, 5, 6]),
        'from photos.png',
      );
      expect(stored.endsWith('_from_photos.png'), isTrue);
      expect(await (await repository.localNotesFile(stored))?.readAsBytes(), [
        4,
        5,
        6,
      ]);
    });

    test('a missing file reads as null and deletes quietly', () async {
      expect(await repository.localNotesFile('nope.png'), isNull);
      await repository.deleteLocalNotesFile('nope.png');
    });

    test('notesVersion bumps only on note CRUD', () async {
      final int before = StudioRepository.notesVersion.value;
      final int id = await repository.insertNote(
        StudioNote(title: 'Version note', body: 'hi'),
      );
      expect(StudioRepository.notesVersion.value, before + 1);
      await repository.updateNote(
        StudioNote(id: id, title: 'Version note', body: 'hi!'),
      );
      expect(StudioRepository.notesVersion.value, before + 2);
      // A feed-mark write bumps version, never notesVersion.
      await repository.setFeedMarkFields(
        'journal:$id',
        favorite: true,
        title: 'Version note',
      );
      expect(StudioRepository.notesVersion.value, before + 2);
      await repository.deleteNote(id);
      expect(StudioRepository.notesVersion.value, before + 3);
    });
  });
}
