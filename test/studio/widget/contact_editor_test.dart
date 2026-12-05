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

/// The contact image pick (file-picker round, 2026-12-04): a
/// bytes-only pick (Android content URIs, e.g. Google Photos)
/// stores into `studio_contacts/` and shows as a grid tile —
/// the image itself, with a delete icon and its file name
/// below — not just the circular avatar, where a picked file
/// that failed to render would be invisible. No live reads:
/// the picker is faked, the file bytes are a 1x1 PNG.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late ContactRepository repository;
  late Directory supportDir;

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
    repository = ContactRepository(database: env.sqlite);
    supportDir = await Directory.systemTemp.createTemp('contact-phone');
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
    await env.sqlite.customStatement('DELETE FROM contacts');
  });

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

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

  Future<void> openDialog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showContactEditDialog(context, repository),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    expect(find.text('Add a contact'), findsOneWidget);
  }

  Future<_FakeFilePicker> pickBytes(WidgetTester tester, String name) async {
    final _FakeFilePicker picker = _FakeFilePicker([
      PlatformFile(name: name, size: pngBytes.length, bytes: pngBytes),
    ]);
    FilePicker.platform = picker;
    await tester.tap(dialogText('Pick from device'));
    await pumpUntil(
      tester,
      // The name appears with the tile, and both the avatar
      // circle and the tile render the stored file.
      () =>
          find.text(name).evaluate().isNotEmpty &&
          find.byType(Image).evaluate().length == 2,
    );
    return picker;
  }

  testWidgets('bytes-only pick shows a grid tile with its name', (
    tester,
  ) async {
    await openDialog(tester);
    final _FakeFilePicker picker = await pickBytes(tester, 'avatar.png');

    expect(picker.withDataRequested, isTrue);
    // The pick routes through the system Files UI (custom
    // type with the shared image extensions), not the Gallery
    // app's FileType.image path.
    expect(picker.typeRequested, FileType.custom);
    expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
    // The tile shows the image (avatar circle + grid tile both
    // render the stored file) and the picked file's name below
    // it — not the store's timestamped name.
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.text('avatar.png'), findsOneWidget);
    // The tile has its own delete icon, next to the Remove
    // button.
    expect(find.byIcon(Icons.close), findsNWidgets(2));

    // The tile delete removes the image (and its name).
    await tester.tap(find.byTooltip('Remove image'));
    await tester.pumpAndSettle();
    expect(find.text('avatar.png'), findsNothing);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('a picker failure shows an error', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([])
      ..errorToThrow = Exception('no app to handle the pick');
    FilePicker.platform = picker;

    await openDialog(tester);
    await tester.tap(dialogText('Pick from device'));
    await tester.pumpAndSettle();

    // The dialog stays open with a visible error instead of
    // silently dropping the failed pick.
    expect(find.text('Add a contact'), findsOneWidget);
    expect(find.textContaining('Could not pick a file:'), findsOneWidget);
    expect(picker.typeRequested, FileType.custom);
    expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
  });

  testWidgets('bytes-only pick saves the local image with the contact', (
    tester,
  ) async {
    await openDialog(tester);
    await pickBytes(tester, 'avatar.png');

    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Name',
      ),
      'Juno',
    );
    await tester.tap(dialogText('Add method'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Username or link',
      ),
      '@juno',
    );
    // The method dialog's Save: scoped through its own
    // 'Username or link' field — 'Add method' alone matches
    // both dialogs (the editor's button and this dialog's
    // title), so scoping by the dialog title is ambiguous.
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.widgetWithText(TextField, 'Username or link'),
          matching: find.byType(AlertDialog),
        ),
        matching: find.text('Save'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(AlertDialog, 'Add a contact'),
        matching: find.text('Save'),
      ),
    );
    await env.settle(tester, animating: true);

    await tester.runAsync(() async {
      final List<Contact> contacts = await repository.all();
      expect(contacts.length, 1);
      final CharacterImage? image = contacts.single.image;
      expect(image, isNotNull);
      expect(image!.isLocal, isTrue);
      final File? stored = await repository.localImageFile(image.path);
      expect(stored, isNotNull);
      expect(await stored!.readAsBytes(), pngBytes);
    });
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
