import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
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

/// The 2026-12-04 phone fix at the template picker: pick-a-file
/// must store a bytes-only pick (Android content URIs, e.g.
/// Google Photos) instead of silently dropping it, and the
/// attached image must preview in the editor as a grid tile —
/// image, delete button, file name below — never a list row. No
/// live reads: the picker is faked.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late IdentityClient identities;
  late RouterDrawerController drawerController;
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
    identities = IdentityClient(database: env.sqlite);
    drawerController = RouterDrawerController(destinations: rootDestintations);
    supportDir = await Directory.systemTemp.createTemp('templates-phone');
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
    identities.dispose();
    await env.dispose();
    await supportDir.delete(recursive: true);
  });

  setUp(() async {
    await env.sqlite.customStatement('DELETE FROM studio_templates_table');
    final Directory imagesDir = Directory(
      '${supportDir.path}/studio_templates',
    );
    if (imagesDir.existsSync()) {
      for (final FileSystemEntity entity in imagesDir.listSync()) {
        await entity.delete(recursive: true);
      }
    }
  });

  Widget wrapPage() => env.app(
    const CustomRequestsPage(),
    providers: [
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: drawerController,
      ),
      ChangeNotifierProvider<IdentityClient>.value(value: identities),
      Provider<AppStorage>.value(value: storage),
    ],
  );

  Future<void> openNewTemplateDialog(WidgetTester tester) async {
    await tester.pumpWidget(wrapPage());
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('Add template'));
    await env.settle(tester, animating: true);
    expect(find.text('New template'), findsOneWidget);
  }

  testWidgets('bytes-only pick stores the template image', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([
      PlatformFile(name: 'owo.png', size: pngBytes.length, bytes: pngBytes),
    ]);
    FilePicker.platform = picker;

    await openNewTemplateDialog(tester);
    // The Images section sits below the fold in the 800x600
    // test viewport: scroll it into view first, or the tap
    // lands outside the root and the pick never happens.
    await tester.ensureVisible(find.text('Pick a file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick a file'));
    // The bytes store is real file I/O, which env.settle does not
    // track: wait until the preview renders (same pattern as
    // settleSections in published_test.dart) instead of trusting one
    // settle — under load the store can land after it.
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (find.byType(TemplateImageView).evaluate().isNotEmpty) break;
      }
    });
    await tester.pump();

    expect(picker.withDataRequested, isTrue);
    // The pick routes through the system Files UI (custom
    // type with the shared image extensions), not the Gallery
    // app's FileType.image path.
    expect(picker.typeRequested, FileType.custom);
    expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
    expect(find.byType(TemplateImageView), findsOneWidget);
    // The grid tile, not a list row: the image with the picked
    // file name below it (the store's timestamp prefix is not
    // part of the name the user picked).
    expect(find.byType(StudioEditorImageTile), findsOneWidget);
    expect(find.text('owo.png'), findsOneWidget);
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Name *',
      ),
      'Fullbody digital',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Cost',
      ),
      '25',
    );
    // The Save button sits at the bottom of the dialog: bring
    // it into view first, or the tap misses it.
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);

    // Repository + file reads at the end of the body run in
    // runAsync: with no pump after them, the fake async zone
    // never delivers their results.
    await tester.runAsync(() async {
      final List<StudioTemplate> templates = await repository.allTemplates();
      expect(templates.length, 1);
      expect(templates.single.images.length, 1);
      final CharacterImage image = templates.single.images.single;
      expect(image.isLocal, isTrue);
      final File? stored = await repository.localTemplateFile(image.path);
      expect(stored, isNotNull);
      expect(await stored!.readAsBytes(), pngBytes);
    });
  });

  testWidgets('a picker failure shows an error', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([])
      ..errorToThrow = Exception('no app to handle the pick');
    FilePicker.platform = picker;

    await openNewTemplateDialog(tester);
    // The Images section sits below the fold in the 800x600
    // test viewport: scroll it into view first, or the tap
    // lands outside the root and the pick never happens.
    await tester.ensureVisible(find.text('Pick a file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick a file'));
    await env.settle(tester, animating: true);

    // The dialog stays open with a visible error instead of
    // silently dropping the failed pick.
    expect(find.text('New template'), findsOneWidget);
    expect(find.textContaining('Could not pick a file:'), findsOneWidget);
    expect(picker.typeRequested, FileType.custom);
    expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
    expect(await tester.runAsync(() => repository.allTemplates()), isEmpty);
  });

  testWidgets('a pick with neither path nor bytes shows an error', (
    tester,
  ) async {
    FilePicker.platform = _FakeFilePicker([
      PlatformFile(name: 'ghost.png', size: 0),
    ]);

    await openNewTemplateDialog(tester);
    // The Images section sits below the fold in the 800x600
    // test viewport: scroll it into view first, or the tap
    // lands outside the root and the pick never happens.
    await tester.ensureVisible(find.text('Pick a file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick a file'));
    await env.settle(tester, animating: true);

    // The dialog stays open with a visible error instead of
    // silently dropping the pick.
    expect(find.text('New template'), findsOneWidget);
    expect(find.textContaining('Could not save that image'), findsOneWidget);
    expect(await tester.runAsync(() => repository.allTemplates()), isEmpty);
  });
}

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
