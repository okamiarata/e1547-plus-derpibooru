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

    /// Manual-first ordering (Okami, 2026-12-05): manually added
    /// files sit at the top of every reference list, then newest
    /// first — one shared comparator, applied by
    /// `StudioRepository.allReferences`.
    group('manual-first ordering', () {
      StudioReference reference({
        int? id,
        required String title,
        StudioReferenceKind kind = StudioReferenceKind.link,
        String path = 'https://example.com/x.png',
        DateTime? createdAt,
      }) => StudioReference(
        id: id,
        title: title,
        kind: kind,
        path: path,
        createdAt: createdAt,
      );

      test('a file beats a newer link', () {
        final List<StudioReference> sorted = [
          reference(title: 'new link', createdAt: DateTime(2026, 12, 5)),
          reference(
            title: 'old file',
            kind: StudioReferenceKind.file,
            path: 'old.png',
          ),
        ]..sort(compareReferencesManualFirst);
        expect(sorted.map((item) => item.title), ['old file', 'new link']);
      });

      test('a local video file beats a newer remote video', () {
        final List<StudioReference> sorted = [
          reference(
            title: 'remote video',
            kind: StudioReferenceKind.video,
            path: 'https://example.com/clip.mp4',
            createdAt: DateTime(2026, 12, 5),
          ),
          reference(
            title: 'local video',
            kind: StudioReferenceKind.video,
            path: 'clip.mp4',
          ),
        ]..sort(compareReferencesManualFirst);
        expect(sorted.map((item) => item.title), [
          'local video',
          'remote video',
        ]);
      });

      test('newest first within each group, id breaks ties', () {
        final List<StudioReference> sorted = [
          reference(
            id: 1,
            title: 'older file',
            kind: StudioReferenceKind.file,
            path: 'a.png',
          ),
          reference(
            id: 3,
            title: 'newer file',
            kind: StudioReferenceKind.file,
            path: 'b.png',
            createdAt: DateTime(2026, 12, 3),
          ),
          reference(
            id: 2,
            title: 'same-day file',
            kind: StudioReferenceKind.file,
            path: 'c.png',
            createdAt: DateTime(2026, 12, 3),
          ),
          reference(title: 'newer link', createdAt: DateTime(2026, 12, 5)),
          reference(title: 'older link', createdAt: DateTime(2026, 12, 2)),
        ]..sort(compareReferencesManualFirst);
        expect(sorted.map((item) => item.title), [
          'newer file',
          'same-day file',
          'older file',
          'newer link',
          'older link',
        ]);
      });

      test('allReferences lists the older file above the newer link', () async {
        await repository.insertReference(
          reference(
            title: 'old file',
            kind: StudioReferenceKind.file,
            path: 'old.png',
          ),
        );
        await repository.insertReference(reference(title: 'new link'));
        final List<StudioReference> all = await repository.allReferences();
        expect(all.map((item) => item.title), ['old file', 'new link']);
      });

      test('allReferences(workId:) sorts the same way', () async {
        final int workId = await repository.insertWork(
          StudioWork(title: 'Work'),
        );
        await repository.insertReference(
          reference(
            title: 'old file',
            kind: StudioReferenceKind.file,
            path: 'old.png',
          ).copyWith(workId: workId),
        );
        await repository.insertReference(
          reference(title: 'new link').copyWith(workId: workId),
        );
        final List<StudioReference> all = await repository.allReferences(
          workId: workId,
        );
        expect(all.map((item) => item.title), ['old file', 'new link']);
      });
    });
  });
}
