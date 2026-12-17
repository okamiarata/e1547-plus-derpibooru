import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/upload/upload.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The Upload page pick-a-file flow (2026-12-04 phone fix): a
/// path-less pick from Android (content URI, e.g. Google Photos)
/// must still preview from the withData bytes and save as a draft
/// instead of being silently dropped, and a pick with neither path
/// nor bytes must show an error instead of dropping it.
///
/// No live reads: the picker is faked, no accounts are configured.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late IdentityClient identities;
  late RouterDrawerController drawerController;
  late Directory supportDir;

  /// A 1x1 PNG, the bytes a bytes-only pick from Android would
  /// carry (same image as the materials and references tests).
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
    identities = IdentityClient(database: env.sqlite);
    // The page reads the active identity while building, so
    // the client needs an activated one — a signed-in
    // 'tester' on the fake server (same pattern as
    // notifications_test.dart). Without this the build throws
    // 'IdentityClient was not activated' and the page never
    // renders its file card.
    final Identity tester = await identities.add(
      IdentityRequest(host: env.fake.url, username: 'tester'),
    );
    await identities.activate(tester.id);
    drawerController = RouterDrawerController(destinations: rootDestintations);
    supportDir = await Directory.systemTemp.createTemp('upload-picker');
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
    // No read of FilePicker.platform here: in file_picker
    // 10.3.10 its getter throws LateInitializationError until
    // some instance has been assigned, and nothing in this
    // test process assigns one before setUpAll. The other
    // picker tests in this repo only ever assign a fake and
    // never read or restore the real platform, and each test
    // file runs in its own process, so this file does the
    // same: every test assigns its fake before use.
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    identities.dispose();
    await env.dispose();
    await supportDir.delete(recursive: true);
  });

  setUp(() async {
    for (final UploadDraft draft in await repository.allDrafts()) {
      await repository.deleteDraft(draft.id!);
    }
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Widget wrapPage() => env.app(
    const UploadPage(),
    providers: [
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: drawerController,
      ),
      ChangeNotifierProvider<IdentityClient>.value(value: identities),
      Provider<AppStorage>.value(value: storage),
    ],
  );

  displayTest('path-less pick with bytes stores the draft and previews it', (
    tester,
  ) async {
    final _FakeFilePicker picker = _FakeFilePicker([
      PlatformFile(name: 'owo.png', size: pngBytes.length, bytes: pngBytes),
    ]);
    FilePicker.platform = picker;

    await tester.pumpWidget(wrapPage());
    await env.settle(tester);

    await tester.tap(find.text('Pick a file'));
    await env.settle(tester);

    expect(picker.withDataRequested, isTrue);
    // §640: the preview is the picked image from the bytes,
    // whole and uncropped (contain), filename below.
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is MemoryImage,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.fit == BoxFit.contain,
      ),
      findsOneWidget,
    );
    expect(find.text('owo.png'), findsOneWidget);
    expect(find.byTooltip('Remove file'), findsOneWidget);

    await tester.tap(find.byTooltip('Save draft'));
    // The draft store is real file I/O, which env.settle does not
    // track: poll until the draft lands instead of trusting one
    // settle (same pattern as the materials picker test).
    List<UploadDraft> drafts = [];
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        drafts = await repository.allDrafts();
        if (drafts.isNotEmpty) break;
      }
    });
    await tester.pump();

    expect(drafts, hasLength(1));
    final String? stored = drafts.single.fileName;
    expect(stored, isNotNull);
    // Real file I/O again: the fake async zone never delivers
    // these futures without runAsync (same trap as the poll
    // loop above — materials_test.dart does the same for its
    // stored-file check).
    await tester.runAsync(() async {
      final File? storedFile = await repository.localDraftFile(stored!);
      expect(storedFile, isNotNull);
      expect(await storedFile!.readAsBytes(), pngBytes);
    });
  });

  displayTest('path-less pick with no bytes shows an error, drops nothing', (
    tester,
  ) async {
    FilePicker.platform = _FakeFilePicker([
      PlatformFile(name: 'ghost.png', size: 0),
    ]);

    await tester.pumpWidget(wrapPage());
    await env.settle(tester);

    await tester.tap(find.text('Pick a file'));
    await env.settle(tester);

    // The page stays on "No file picked" with a visible error
    // instead of silently dropping the pick. The error card
    // sits below the fold, so scroll it into view — naming the
    // ListView's Scrollable explicitly, since the page has more
    // than one Scrollable and the default finder throws "Too
    // many elements".
    expect(find.text('No file picked'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('could not be read'),
      400,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.textContaining('could not be read'), findsOneWidget);
    expect(await repository.allDrafts(), isEmpty);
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
