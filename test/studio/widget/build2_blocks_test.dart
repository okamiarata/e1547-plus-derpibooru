import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Build 2, block engine: a lone image block renders large
/// (pool-style, full width), runs of images and grid blocks
/// render as a grid, and a link block renders as a card — and
/// the editor offers both new kinds in its Add-block menu.
///
/// No live reads: the images are plain URLs, rendered through
/// the mocked image client (see test/_support/images.dart).
void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() async {
    await env.dispose();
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

  Widget renderer(List<JournalBlock> blocks) =>
      wrap(Scaffold(body: BlockListView(blocks: blocks)));

  Future<void> pumpRenderer(
    WidgetTester tester,
    List<JournalBlock> blocks,
  ) async {
    await tester.pumpWidget(renderer(blocks));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  JournalBlock image(String url) => JournalBlock.image(kind: 'url', value: url);

  testWidgets('shrink-wrapped BlockListView never captures scroll', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: ListView(
            children: [
              BlockListView(
                blocks: [JournalBlock.text('inside')],
                shrinkWrap: true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final ListView inner = tester
        .widgetList<ListView>(find.byType(ListView))
        .last;
    expect(inner.physics, isA<NeverScrollableScrollPhysics>());
  });

  testWidgets('a lone image block renders large, not as a grid', (
    tester,
  ) async {
    await pumpRenderer(tester, [image('https://example.com/one.png')]);
    // No grid for a single image…
    expect(find.byType(GridView), findsNothing);
    // …and the image spans (nearly) the full width, like a
    // pool image — not a small grid cell.
    final Size size = tester.getSize(find.byType(AspectRatio).first);
    expect(size.width, greaterThan(600));
  });

  testWidgets('two image blocks render as one grid', (tester) async {
    await pumpRenderer(tester, [
      image('https://example.com/one.png'),
      image('https://example.com/two.png'),
    ]);
    expect(find.byType(GridView), findsOneWidget);
    // Both images are in the grid (two network images).
    expect(find.byType(CachedNetworkImage), findsNWidgets(2));
  });

  testWidgets('a grid block renders its images as a grid', (tester) async {
    await pumpRenderer(tester, [
      JournalBlock.grid([
        image('https://example.com/one.png'),
        image('https://example.com/two.png'),
        image('https://example.com/three.png'),
      ]),
    ]);
    expect(find.byType(GridView), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNWidgets(3));
  });

  testWidgets('a link block renders as a card, not bare text', (tester) async {
    await pumpRenderer(tester, [
      JournalBlock.link(
        url: 'https://example.com/article',
        title: 'A fine article',
        description: 'Worth a read.',
      ),
    ]);
    // The card carries the title, the host and the
    // description — a styled card, not a bare hyperlink.
    expect(find.text('A fine article'), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget);
    expect(find.text('Worth a read.'), findsOneWidget);
    expect(find.byType(Card), findsOneWidget);
  });

  group('BlockEditor', () {
    testWidgets('the Add-block menu offers grid and link', (tester) async {
      await tester.pumpWidget(
        wrap(_EditorHost(initialBlocks: const [], onChanged: (_) {})),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add block'));
      await tester.pumpAndSettle();
      expect(find.text('Add Image grid'), findsOneWidget);
      expect(find.text('Add Link'), findsOneWidget);
    });

    testWidgets('adding a link block through the dialog saves it', (
      tester,
    ) async {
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
      await tester.tap(find.text('Add Link'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Link URL *'),
        'https://example.com/article',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Card title (optional)'),
        'A fine article',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(latest, [
        JournalBlock.link(
          url: 'https://example.com/article',
          title: 'A fine article',
        ),
      ]);
    });
  });
}

/// A minimal host for the block editor, like the one in
/// block_editor_test.dart: the editor plus its onChanged sink.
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
      body: BlockEditor(
        initialBlocks: widget.initialBlocks,
        onChanged: widget.onChanged,
      ),
    );
  }
}
