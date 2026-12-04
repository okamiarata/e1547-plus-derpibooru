import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The reference file store: the path-based store keeps working,
/// and the bytes fallback (a pick without a readable path, e.g. an
/// Android content URI) writes the same bytes into the references
/// folder.
void main() {
  group('StudioRepository reference files', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('references');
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

    test('bytes: stores the bytes and reads them back', () async {
      final Uint8List bytes = Uint8List.fromList([1, 2, 3, 4, 5]);
      final String stored = await repository.storeLocalReferenceBytes(
        bytes,
        'from photos.png',
      );
      expect(stored, contains('from_photos.png'));
      final File? file = await repository.localReferenceFile(stored);
      expect(file, isNotNull);
      expect(await file!.readAsBytes(), bytes);
    });

    test('bytes: a second store does not overwrite the first', () async {
      final String first = await repository.storeLocalReferenceBytes(
        Uint8List.fromList([1]),
        'same.png',
      );
      final String second = await repository.storeLocalReferenceBytes(
        Uint8List.fromList([2]),
        'same.png',
      );
      expect(first, isNot(second));
      expect(
        await (await repository.localReferenceFile(first))!.readAsBytes(),
        [1],
      );
      expect(
        await (await repository.localReferenceFile(second))!.readAsBytes(),
        [2],
      );
    });

    test('path: copying a file still works', () async {
      final File source = File('${supportDir.path}/sketch.png');
      await source.writeAsBytes([9, 8, 7]);
      final String stored = await repository.storeLocalReference(
        source,
        'sketch.png',
      );
      final File? file = await repository.localReferenceFile(stored);
      expect(file, isNotNull);
      expect(await file!.readAsBytes(), [9, 8, 7]);
    });
  });
}
