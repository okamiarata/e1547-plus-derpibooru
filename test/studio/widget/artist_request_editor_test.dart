import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The 2026-12-04 phone fix at the artist-request delivered
/// file: pick-a-file must store a bytes-only pick (Android
/// content URIs, e.g. Google Photos) instead of silently
/// dropping it, and the attached file must preview in the
/// editor as a grid tile — the image itself (or a file icon),
/// a delete button, and the file name below — never the old
/// list row with just the name. No live reads: the picker is
/// faked.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late Directory supportDir;

  /// A 1x1 PNG, the bytes a bytes-only pick from Android would
  /// carry (same image as the references tests store).
  final Uint8List pngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
    'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
  );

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
    supportDir = await Directory.systemTemp.createTemp('artist-requests-phone');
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
    await env.sqlite.customStatement('DELETE FROM artist_requests');
    final Directory filesDir = Directory(
      '${supportDir.path}/studio_artist_requests',
    );
    if (filesDir.existsSync()) {
      for (final FileSystemEntity entity in filesDir.listSync()) {
        await entity.delete(recursive: true);
      }
    }
  });

  /// Opens the editor for [request] from a host button: the
  /// dialog takes the repository straight, so no contact page
  /// is needed to reach it.
  Future<void> openEditor(WidgetTester tester, ArtistRequest request) async {
    await tester.pumpWidget(
      env.app(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showArtistRequestEditor(
                  context,
                  repository: repository,
                  artistContactId: request.artistContactId,
                  request: request,
                ),
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Open editor'));
    await env.settle(tester, animating: true);
    expect(find.text('Edit artist request'), findsOneWidget);
  }

  Future<ArtistRequest> insertDeliveredRequest() async {
    final int id = await repository.insertArtistRequest(
      ArtistRequest(
        artistContactId: 1,
        description: 'Sketch for me',
        status: ArtistRequestStatus.delivered,
      ),
    );
    return (await repository.allArtistRequests()).singleWhere(
      (request) => request.id == id,
    );
  }

  testWidgets('bytes-only pick stores the delivered file', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([
      PlatformFile(name: 'art.png', size: pngBytes.length, bytes: pngBytes),
    ]);
    FilePicker.platform = picker;
    final ArtistRequest request = await insertDeliveredRequest();

    await openEditor(tester, request);
    // The delivered section sits below the fold in the 800x600
    // test viewport: scroll it into view first, or the tap
    // lands outside the root and the pick never happens.
    await tester.ensureVisible(find.text('Pick delivered file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick delivered file'));
    // The bytes store is real file I/O, which env.settle does not
    // track: wait until the preview tile renders (same pattern as
    // settleSections in published_test.dart) instead of trusting
    // one settle — under load the store can land after it.
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (find.byType(StudioEditorImageTile).evaluate().isNotEmpty) break;
      }
    });
    await tester.pump();

    expect(picker.withDataRequested, isTrue);
    // The grid tile, not a list row: the image with the picked
    // file name below it (the store's timestamp prefix is not
    // part of the name the user picked).
    expect(find.byType(StudioEditorImageTile), findsOneWidget);
    expect(find.text('art.png'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);

    // Repository + file reads at the end of the body run in
    // runAsync: with no pump after them, the fake async zone
    // never delivers their results.
    await tester.runAsync(() async {
      final List<ArtistRequest> requests = await repository.allArtistRequests();
      expect(requests.length, 1);
      final String? deliveredFile = requests.single.deliveredFile;
      expect(deliveredFile, isNotNull);
      final File? stored = await artistRequestFile(deliveredFile!);
      expect(stored, isNotNull);
      expect(await stored!.readAsBytes(), pngBytes);
    });
  });

  testWidgets('a pick with neither path nor bytes shows an error', (
    tester,
  ) async {
    FilePicker.platform = _FakeFilePicker([
      PlatformFile(name: 'ghost.png', size: 0),
    ]);
    final ArtistRequest request = await insertDeliveredRequest();

    await openEditor(tester, request);
    // The delivered section sits below the fold in the 800x600
    // test viewport: scroll it into view first, or the tap
    // lands outside the root and the pick never happens.
    await tester.ensureVisible(find.text('Pick delivered file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick delivered file'));
    await env.settle(tester, animating: true);

    // The dialog stays open with a visible error instead of
    // silently dropping the pick.
    expect(find.text('Edit artist request'), findsOneWidget);
    expect(find.textContaining('Could not save that file'), findsOneWidget);
    expect(
      await tester.runAsync(
        () async => (await repository.allArtistRequests()).single.deliveredFile,
      ),
      isNull,
    );
  });
}

/// A [FilePicker] that returns a fixed list of files, recording
/// whether the caller asked for the bytes (withData) — the bit
/// that matters on Android content URIs.
class _FakeFilePicker extends FilePicker {
  _FakeFilePicker(this.files);

  final List<PlatformFile> files;

  bool? withDataRequested;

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
    return FilePickerResult(files);
  }
}
