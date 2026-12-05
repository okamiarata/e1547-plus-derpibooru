import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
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

/// The 2026-12-04 phone fix at the character editor: pick-a-file
/// must store a bytes-only pick (Android content URIs, e.g.
/// Google Photos) instead of silently dropping it, and the
/// pending-image preview must show the picked image instead of
/// the placeholder icon. No live reads: the picker is faked.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository repository;
  late IdentityClient identities;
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
    repository = CharacterRepository(database: env.sqlite);
    identities = IdentityClient(database: env.sqlite);
    supportDir = await Directory.systemTemp.createTemp('character-phone');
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
    // Raw deletes instead of repository.delete: deleting a
    // character removes its local images through
    // getApplicationSupportDirectory() (a platform channel),
    // which never answers inside the fake async zone without a
    // pump — the next test then hangs before its first pump
    // (same trap as in work_link_marks_test.dart).
    await env.sqlite.customStatement('DELETE FROM characters_table');
    final Directory imagesDir = Directory('${supportDir.path}/characters');
    if (imagesDir.existsSync()) {
      for (final FileSystemEntity entity in imagesDir.listSync()) {
        await entity.delete(recursive: true);
      }
    }
  });

  Widget wrapEditor() => env.app(
    const CharacterEditorPage(),
    providers: [
      ChangeNotifierProvider<IdentityClient>.value(value: identities),
      Provider<AppStorage>.value(value: storage),
    ],
  );

  Future<void> openEditor(WidgetTester tester) async {
    await tester.pumpWidget(wrapEditor());
    await env.settle(tester, animating: true);
    expect(find.text('New character'), findsOneWidget);
  }

  testWidgets('bytes-only pick previews and saves the image', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([
      PlatformFile(name: 'owo.png', size: pngBytes.length, bytes: pngBytes),
    ]);
    FilePicker.platform = picker;

    await openEditor(tester);
    // Name first, by label: it sits at the top of the form, and
    // once the list is scrolled down it is unmounted, so
    // TextField.first would be another field and Save would reject
    // the empty name.
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Name *',
      ),
      'Luna',
    );
    // The Images section sits below the fold: scroll it into
    // view first, or the button is never built. The scrollable
    // must be named explicitly: the page also has the images
    // GridView's Scrollable, so the default
    // find.byType(Scrollable) finds two and throws "Too many
    // elements" (ensureVisible delegates to scrollUntilVisible
    // with that same default).
    await tester.scrollUntilVisible(
      find.text('Add from device'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Add from device'));
    await env.settle(tester, animating: true);

    expect(picker.withDataRequested, isTrue);
    // The pick routes through the system Files UI (custom
    // type with the shared image extensions), not the Gallery
    // app's FileType.image path.
    expect(picker.typeRequested, FileType.custom);
    expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
    // The pending image shows the picked bytes, not the
    // placeholder icon.
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is MemoryImage,
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);

    // Repository + file reads at the end of the body run in
    // runAsync: with no pump after them, the fake async zone
    // never delivers their results.
    await tester.runAsync(() async {
      final List<StudioCharacter> characters = await repository.all();
      expect(characters.length, 1);
      expect(characters.single.images.length, 1);
      final CharacterImage image = characters.single.images.single;
      expect(image.isLocal, isTrue);
      final File? stored = await repository.localImageFile(image.path);
      expect(stored, isNotNull);
      expect(await stored!.readAsBytes(), pngBytes);
    });
  });

  testWidgets('a picker failure shows the form error', (tester) async {
    final _FakeFilePicker picker = _FakeFilePicker([])
      ..errorToThrow = Exception('no app to handle the pick');
    FilePicker.platform = picker;

    await openEditor(tester);
    await tester.scrollUntilVisible(
      find.text('Add from device'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Add from device'));
    await env.settle(tester, animating: true);

    // The form error sits at the bottom of the form, below
    // the fold after scrolling to the Images section: bring
    // it into view before asserting it renders.
    await tester.scrollUntilVisible(
      find.text('Save character'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();

    // The form error renders visibly instead of the failed
    // pick vanishing silently.
    expect(find.textContaining('Could not pick a file:'), findsOneWidget);
    expect(picker.typeRequested, FileType.custom);
    expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
  });

  testWidgets('a pick with a path still saves the image', (tester) async {
    final File real = File('${supportDir.path}/real.png');
    // Real file IO in a test body needs runAsync: without a pump
    // after it, the fake async zone never delivers it.
    await tester.runAsync(() => real.writeAsBytes(pngBytes));
    FilePicker.platform = _FakeFilePicker([
      PlatformFile(name: 'real.png', size: pngBytes.length, path: real.path),
    ]);

    await openEditor(tester);
    // Name first, by label: it sits at the top of the form, and
    // once the list is scrolled down it is unmounted, so
    // TextField.first would be another field and Save would reject
    // the empty name.
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Name *',
      ),
      'Luna',
    );
    // The Images section sits below the fold: scroll it into
    // view first, or the button is never built. The scrollable
    // must be named explicitly: the page also has the images
    // GridView's Scrollable, so the default
    // find.byType(Scrollable) finds two and throws "Too many
    // elements" (ensureVisible delegates to scrollUntilVisible
    // with that same default).
    await tester.scrollUntilVisible(
      find.text('Add from device'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Add from device'));
    await env.settle(tester, animating: true);

    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is FileImage,
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);

    // Repository + file reads at the end of the body run in
    // runAsync: with no pump after them, the fake async zone
    // never delivers their results.
    await tester.runAsync(() async {
      final List<StudioCharacter> characters = await repository.all();
      expect(characters.length, 1);
      expect(characters.single.images.length, 1);
      final File? stored = await repository.localImageFile(
        characters.single.images.single.path,
      );
      expect(stored, isNotNull);
      expect(await stored!.readAsBytes(), pngBytes);
    });
  });

  testWidgets('a stale path with bytes still previews and saves', (
    tester,
  ) async {
    // Android content URIs can come back with a path that is
    // already gone AND the bytes: the preview and the save must
    // use the bytes instead of the dead path, or the pick looks
    // dead and the save fails.
    final _FakeFilePicker picker = _FakeFilePicker([
      PlatformFile(
        name: 'stale.png',
        size: pngBytes.length,
        path: '${supportDir.path}/gone.png',
        bytes: pngBytes,
      ),
    ]);
    FilePicker.platform = picker;

    await openEditor(tester);
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Name *',
      ),
      'Luna',
    );
    await tester.scrollUntilVisible(
      find.text('Add from device'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Add from device'));
    await env.settle(tester, animating: true);

    expect(picker.withDataRequested, isTrue);
    // The bytes preview, not a blank tile from the dead path.
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is MemoryImage,
      ),
      findsOneWidget,
    );
    // The grid tile shows the file name below the image.
    expect(find.text('stale.png'), findsOneWidget);
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);

    await tester.runAsync(() async {
      final List<StudioCharacter> characters = await repository.all();
      expect(characters.length, 1);
      expect(characters.single.images.length, 1);
      final File? stored = await repository.localImageFile(
        characters.single.images.single.path,
      );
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
