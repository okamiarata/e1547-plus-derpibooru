import 'dart:convert';
import 'dart:io';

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

/// The notes image folder, end to end (round 25, agent G item 5):
/// a picked file stores into `studio_notes/` and renders — as a
/// block-editor image block, as a renderer file tile, and as a
/// note editor attached image.
///
/// No live reads: the picker is faked, the file bytes are a 1x1
/// PNG, everything else reads straight from the in-memory
/// database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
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
    // Widget tests have no path_provider implementation: mock
    // the support directory to a temp dir (like published_test),
    // so the notes folder helpers have somewhere to write.
    supportDir = await Directory.systemTemp.createTemp('round25-notes-ui');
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
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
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

  /// Pumps until [isSettled] is true (local stores do not count
  /// towards `env.settle`'s HTTP in-flight count).
  Future<void> pumpUntil(WidgetTester tester, bool Function() isSettled) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (isSettled()) break;
      }
    });
    await tester.pump();
  }

  Finder dialogText(String text) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

  testWidgets('a stored file block renders as an image', (tester) async {
    // Real file IO in a test body needs runAsync.
    final String stored = (await tester.runAsync(
      () => repository.storeLocalNotesFileBytes(testPngBytes, 'owo.png'),
    ))!;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: BlockListView(
            blocks: [
              JournalBlock.image(
                kind: 'file',
                value: stored,
                caption: 'File caption',
              ),
            ],
            shrinkWrap: true,
          ),
        ),
      ),
    );
    await pumpUntil(tester, () => find.byType(Image).evaluate().isNotEmpty);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('File caption'), findsOneWidget);
  });

  testWidgets('block editor file pick stores the file', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([
      PlatformFile(
        name: 'picked.png',
        size: testPngBytes.length,
        bytes: testPngBytes,
      ),
    ]);
    FilePicker.platform = picker;
    List<JournalBlock> latest = const [];
    await tester.pumpWidget(
      wrap(
        _EditorHost(
          initialBlocks: const [],
          onChanged: (blocks) => latest = blocks,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Image'));
    await tester.pumpAndSettle();
    await tester.tap(dialogText('File'));
    await tester.pumpAndSettle();
    await tester.tap(dialogText('Pick a file'));
    await pumpUntil(
      tester,
      () => latest.any(
        (block) =>
            block.type == JournalBlockType.image &&
            block.imageKind == 'file' &&
            block.imageValue.isNotEmpty,
      ),
    );

    // The picker was asked for bytes (Android content URIs).
    expect(picker.withDataRequested, isTrue);
    // The pick routes through the system Files UI (custom
    // type with the shared image extensions), not the Gallery
    // app's FileType.image path.
    expect(picker.typeRequested, FileType.custom);
    expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
    final JournalBlock block = latest.single;
    expect(block.imageKind, 'file');
    // The stored file is really in the notes folder.
    final String stored = block.imageValue;
    final bool exists =
        (await tester.runAsync(() => repository.localNotesFile(stored))) !=
        null;
    expect(exists, isTrue);
    // The editor row shows the file kind.
    expect(find.text('Local file'), findsOneWidget);
    // …and previews the picked file, with its name below —
    // the row used to show only the raw stored value, so a
    // picked file looked dead in the editor.
    await pumpUntil(tester, () => find.byType(Image).evaluate().isNotEmpty);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('picked.png'), findsOneWidget);
  });

  testWidgets('note editor attach-image file pick stores the file', (
    tester,
  ) async {
    final _FakeFilePicker picker = _FakeFilePicker([
      PlatformFile(
        name: 'attached.png',
        size: testPngBytes.length,
        bytes: testPngBytes,
      ),
    ]);
    FilePicker.platform = picker;
    // A tall surface: the editor is a lazy ListView and the
    // 'Attach image' button sits below the fold otherwise.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      wrap(const NoteEditorPage(initialType: StudioNoteType.note)),
    );
    await pumpUntil(
      tester,
      () => find.text('Attach image').evaluate().isNotEmpty,
    );

    await tester.tap(find.text('Attach image'));
    await tester.pumpAndSettle();
    await tester.tap(dialogText('File'));
    await tester.pumpAndSettle();
    await tester.tap(dialogText('Pick a file'));
    await pumpUntil(tester, () => find.byType(Image).evaluate().isNotEmpty);

    expect(picker.withDataRequested, isTrue);
    // The pick routes through the system Files UI (custom
    // type with the shared image extensions), not the Gallery
    // app's FileType.image path.
    expect(picker.typeRequested, FileType.custom);
    expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
    expect(find.byType(Image), findsOneWidget);
    // The grid tile shows the picked file's name below the
    // image — not the store's timestamped name.
    expect(find.text('attached.png'), findsOneWidget);
  });

  testWidgets('block editor picker failure shows an error', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([])
      ..errorToThrow = Exception('no app to handle the pick');
    FilePicker.platform = picker;
    List<JournalBlock> latest = const [];
    await tester.pumpWidget(
      wrap(
        _EditorHost(
          initialBlocks: const [],
          onChanged: (blocks) => latest = blocks,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Image'));
    await tester.pumpAndSettle();
    await tester.tap(dialogText('File'));
    await tester.pumpAndSettle();
    await tester.tap(dialogText('Pick a file'));
    await tester.pumpAndSettle();

    // The dialog stays open with a visible error instead of
    // silently dropping the failed pick.
    expect(find.text('Add image'), findsOneWidget);
    expect(find.textContaining('Could not pick a file:'), findsOneWidget);
    expect(picker.typeRequested, FileType.custom);
    expect(latest, isEmpty);
  });

  testWidgets('note attach picker failure shows an error', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([])
      ..errorToThrow = Exception('no app to handle the pick');
    FilePicker.platform = picker;
    // A tall surface: the editor is a lazy ListView and the
    // 'Attach image' button sits below the fold otherwise.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      wrap(const NoteEditorPage(initialType: StudioNoteType.note)),
    );
    await pumpUntil(
      tester,
      () => find.text('Attach image').evaluate().isNotEmpty,
    );

    await tester.tap(find.text('Attach image'));
    await tester.pumpAndSettle();
    await tester.tap(dialogText('File'));
    await tester.pumpAndSettle();
    await tester.tap(dialogText('Pick a file'));
    await tester.pumpAndSettle();

    // The dialog stays open with a visible error instead of
    // silently dropping the failed pick.
    expect(find.textContaining('Could not pick a file:'), findsOneWidget);
    expect(picker.typeRequested, FileType.custom);
  });

  testWidgets('a local-file hero renders as the journal card image', (
    tester,
  ) async {
    // The hero value is just a string: the card used to wrap it
    // as a URL, so a locally attached hero showed the
    // broken-image placeholder instead of the file.
    final String stored = (await tester.runAsync(
      () => repository.storeLocalNotesFileBytes(testPngBytes, 'hero.png'),
    ))!;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: JournalEntryCard(
            note: StudioNote(
              title: 'Hero journal',
              type: StudioNoteType.journal,
              images: [NoteImage.file(stored)],
              heroImage: stored,
              heroMode: NoteHeroMode.single,
            ),
          ),
        ),
      ),
    );
    await pumpUntil(tester, () => find.byType(Image).evaluate().isNotEmpty);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.image_not_supported), findsNothing);
  });
}

final Uint8List testPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
  'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
);

/// A [FilePicker] that returns a fixed list of files, recording
/// whether the caller asked for the bytes (withData) — the bit
/// that matters on Android content URIs.
class _FakeFilePicker extends FilePicker {
  _FakeFilePicker(this.files);

  final List<PlatformFile> files;

  bool? withDataRequested;

  /// The pick type and extensions the caller asked for, and an
  /// optional error the pick throws — the studio pickers must
  /// ask for the custom image type (system Files UI), not
  /// [FileType.image] (Gallery app), and a failure must surface.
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

/// A host for the block editor, so `onChanged` can be observed.
class _EditorHost extends StatefulWidget {
  const _EditorHost({required this.initialBlocks, required this.onChanged});

  final List<JournalBlock> initialBlocks;

  final ValueChanged<List<JournalBlock>> onChanged;

  @override
  State<_EditorHost> createState() => _EditorHostState();
}

class _EditorHostState extends State<_EditorHost> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: BlockEditor(
          initialBlocks: widget.initialBlocks,
          onChanged: widget.onChanged,
        ),
      ),
    );
  }
}
