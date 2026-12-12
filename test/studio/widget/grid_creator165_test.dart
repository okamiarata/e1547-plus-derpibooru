import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §165: a Creator element picked into an image grid shows and
/// opens. Its local file lives in `studio_manual/`, while grid
/// image blocks resolve in `studio_notes/` — the import copies
/// it over, and a grid saved before the fix still resolves the
/// original file through the fallback lookup.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late Directory supportDir;
  late String manualFile;

  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
  );

  setUpAll(() async {
    await initializeTestApp();
    supportDir = await Directory.systemTemp.createTemp('grid165');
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
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = StudioRepository(database: env.sqlite);
    manualFile = await repository.storeLocalManualFileBytes(png, 'owo.png');
    await repository.insertManualPublished(
      ManualPublishedWork(title: 'OwO 165', localFile: manualFile),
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

  setUp(() {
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

  Future<void> pumpGridSettled(WidgetTester tester) async {
    int stable = 0;
    await tester.runAsync(() async {
      for (int i = 0; i < 200 && stable < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final bool settled =
            find
                    .descendant(
                      of: find.byType(BlockListView),
                      matching: find.byType(Image),
                    )
                    .evaluate()
                    .length >=
                2 &&
            find.byIcon(Icons.image_not_supported).evaluate().isEmpty;
        stable = settled ? stable + 1 : 0;
      }
    });
    await tester.pump();
  }

  Future<void> pumpUntil(WidgetTester tester, bool Function() isSettled) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (isSettled()) break;
      }
    });
    await tester.pump();
  }

  testWidgets('Creator local work imports into the grid and opens (§165)', (
    tester,
  ) async {
    List<JournalBlock>? imported;
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              imported = await showGridImportDialog(context);
            },
            child: const Text('import grid'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('import grid'));
    await pumpUntil(
      tester,
      () => find.byType(ExpansionTile).evaluate().isNotEmpty,
    );
    // Groups start rolled up (§166): unroll Creator first.
    await tester.tap(find.byType(ExpansionTile).first);
    await tester.pumpAndSettle();
    await pumpUntil(tester, () => find.text('OwO 165').evaluate().isNotEmpty);
    await tester.ensureVisible(find.text('OwO 165'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('OwO 165'),
        matching: find.byType(CheckboxListTile),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Import 1'));
    await pumpUntil(tester, () => imported != null);

    expect(imported, hasLength(1));
    final JournalBlock block = imported!.single;
    expect(block.imageKind, 'file');
    // Copied into studio_notes/: the grid block resolves there.
    expect(block.imageValue, isNot(manualFile));
    expect(await repository.localNotesFile(block.imageValue), isNotNull);

    // The grid shows the image (no broken tile) and tap opens it.
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: BlockListView(
            blocks: [
              JournalBlock.grid([block, block]),
            ],
            shrinkWrap: true,
          ),
        ),
      ),
    );
    await pumpGridSettled(tester);
    expect(find.byIcon(Icons.image_not_supported), findsNothing);
    await tester.tap(
      find
          .descendant(
            of: find.byType(BlockListView),
            matching: find.byType(Image),
          )
          .first,
    );
    await pumpUntil(
      tester,
      () => find.byType(MediaViewerPage).evaluate().isNotEmpty,
    );
    expect(find.byType(MediaViewerPage), findsOneWidget);
  });

  testWidgets('a grid saved before §165 still shows and opens', (tester) async {
    // The pre-fix shape: the block points at the manual file
    // name, which only exists in studio_manual/.
    final JournalBlock legacy = JournalBlock.image(
      kind: 'file',
      value: manualFile,
      caption: 'OwO 165',
    );
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: BlockListView(
            blocks: [
              JournalBlock.grid([legacy, legacy]),
            ],
            shrinkWrap: true,
          ),
        ),
      ),
    );
    await pumpGridSettled(tester);
    expect(find.byIcon(Icons.image_not_supported), findsNothing);
    await tester.tap(
      find
          .descendant(
            of: find.byType(BlockListView),
            matching: find.byType(Image),
          )
          .first,
    );
    await pumpUntil(
      tester,
      () => find.byType(MediaViewerPage).evaluate().isNotEmpty,
    );
    expect(find.byType(MediaViewerPage), findsOneWidget);
  });
}
