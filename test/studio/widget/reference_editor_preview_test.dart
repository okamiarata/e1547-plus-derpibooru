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

/// The reference editor's attached-file preview: the picked or
/// stored file shows as an image in a grid tile — even a single
/// image — with its file name below and a delete button, never
/// as a list row. Written only — the coordinator runs the suite
/// (wave rule: no `flutter test` from a wave-2 agent).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late Directory supportDir;
  late String storedFileName;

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
    supportDir = await Directory.systemTemp.createTemp('reference-preview');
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
    // A 1x1 PNG, stored through the repository like the editor's
    // file picker would store it.
    storedFileName = await repository.storeLocalReferenceBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
        'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
      ),
      'owo.png',
    );
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await supportDir.delete(recursive: true);
    await env.dispose();
  });

  StudioReference fileReference() => StudioReference(
    title: 'File owo',
    kind: StudioReferenceKind.file,
    path: storedFileName,
    categoryType: StudioReferenceCategory.tag,
    categoryValue: 'pony',
  );

  Widget wrapEditor({StudioReference? reference}) => env.app(
    ReferenceEditorPage(reference: reference),
    providers: [Provider<AppStorage>.value(value: storage)],
  );

  /// Waits until [isSettled] is true (or the rounds run out):
  /// local-store reads do not go through `env.settle`'s HTTP
  /// tracking, so a pump-until-finder loop is needed (the
  /// `pumpUntil` pattern in manual_editor_test.dart).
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

  Future<void> pumpEditor(
    WidgetTester tester, {
    StudioReference? reference,
  }) async {
    await tester.pumpWidget(wrapEditor(reference: reference));
    await pumpUntil(tester, () => find.byType(GridView).evaluate().isNotEmpty);
  }

  testWidgets('existing local file previews in a grid tile', (tester) async {
    await pumpEditor(tester, reference: fileReference());

    // The image itself, in a grid (not a list row), with the
    // stored file name below it and a delete button.
    expect(find.byType(GridView), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text(storedFileName), findsOneWidget);
    expect(find.byTooltip('Remove file'), findsOneWidget);
    // The pick button stays as the way to (re)pick. It sits
    // below the fold, under the tall grid tile, so scroll it
    // into view first — and name the ListView's Scrollable
    // explicitly, since the grid has one too (the default
    // find.byType(Scrollable) finds two and throws "Too many
    // elements").
    await tester.scrollUntilVisible(
      find.text('Pick file'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Pick file'), findsOneWidget);
    // No list row for the file.
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('removing the existing file requires a new pick', (tester) async {
    await pumpEditor(tester, reference: fileReference());

    await tester.tap(find.byTooltip('Remove file'));
    await tester.pump();

    expect(find.text(storedFileName), findsNothing);
    expect(find.byType(GridView), findsNothing);
    expect(find.text('Pick file'), findsOneWidget);

    await tester.tap(find.byTooltip('Save reference'));
    await env.settle(tester, animating: true);
    // The validation error renders in a card at the bottom of
    // the form, below the fold, so scroll it into view first
    // (the ListView's Scrollable, named explicitly).
    await tester.scrollUntilVisible(
      find.textContaining('Pick a file first'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.textContaining('Pick a file first'), findsOneWidget);
  });

  testWidgets('a picked file previews in a grid tile', (tester) async {
    FilePicker.platform = _FakeFilePicker([
      PlatformFile(
        name: 'owo.png',
        size: testPngBytes.length,
        bytes: testPngBytes,
      ),
    ]);

    await tester.pumpWidget(wrapEditor());
    await tester.pump();
    // A new editor starts on the link kind: switch to file.
    await tester.tap(find.text('File'));
    await tester.pump();
    await tester.tap(find.text('Pick file'));
    await pumpUntil(tester, () => find.text('owo.png').evaluate().isNotEmpty);

    expect(find.byType(GridView), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    // The pick also fills the empty title from the file name,
    // so the bare text appears twice (title field + tile
    // label): scope the filename assertion to the grid tile.
    expect(
      find.descendant(
        of: find.byType(GridView),
        matching: find.text('owo.png'),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Remove file'), findsOneWidget);

    // Deleting the pending pick clears the preview (the title
    // keeps the name — only the tile must go).
    await tester.tap(find.byTooltip('Remove file'));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(GridView),
        matching: find.text('owo.png'),
      ),
      findsNothing,
    );
    expect(find.byType(GridView), findsNothing);
  });
}

/// A 1x1 PNG, the same inline image as the data-layer tests.
final Uint8List testPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
  'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
);

/// A [FilePicker] that returns a fixed list of files.
class _FakeFilePicker extends FilePicker {
  _FakeFilePicker(this.files);

  final List<PlatformFile> files;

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
    return FilePickerResult(files);
  }
}
