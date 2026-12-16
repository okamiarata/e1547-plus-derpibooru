import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§588 folder tile strip is translucent over the cover', (
    tester,
  ) async {
    const Color accent = Color(0xFFAA0000);
    const SectionFolder folder = SectionFolder(
      id: 'f1',
      section: 'requests',
      title: 'owo',
      itemIds: ['a'],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: const ColorScheme.dark(primary: accent)),
        home: const Scaffold(
          body: SizedBox(
            width: 120,
            height: 144,
            child: SectionFolderTile(
              folder: folder,
              allFolders: [folder],
              index: 0,
              count: 1,
            ),
          ),
        ),
      ),
    );
    expect(find.byType(ElementTile), findsOneWidget);
    // Cover fills the whole tile; the strip overlays it.
    expect(
      tester.getSize(
        find
            .descendant(
              of: find.byType(ElementTile),
              matching: find.byType(ColoredBox),
            )
            .first,
      ),
      const Size(120, 144),
    );
    final Finder strip = find.descendant(
      of: find.byType(ElementTile),
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.color == Colors.black54,
      ),
    );
    expect(strip, findsOneWidget);
    expect(tester.getBottomLeft(strip).dy, 144);
    expect(tester.getTopLeft(strip).dy, lessThan(144));
    // Title white on the strip, counts keep the accent.
    final Text title = tester.widget<Text>(find.text('owo'));
    expect(title.style?.color, Colors.white);
    expect(find.textContaining('1 files · 0 subfolders'), findsOneWidget);
    // §593: counts on one line, standard 1/1.2 post size.
    final Text counts = tester.widget<Text>(
      find.textContaining('1 files · 0 subfolders'),
    );
    expect(counts.maxLines, 1);
    // Folder bubble top-right and white ⋮ in the strip.
    expect(find.byIcon(Icons.folder), findsOneWidget);
    final Icon menu = tester.widget<Icon>(find.byIcon(Icons.more_vert));
    expect(menu.color, Colors.white);
  });

  testWidgets('§588 counts-only strip text keeps accent counts', (
    tester,
  ) async {
    const Color accent = Color(0xFFAA0000);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: const ColorScheme.dark(primary: accent)),
        home: const Scaffold(
          body: FolderCountsText(
            title: 'owo',
            fileCount: 1,
            subfolderCount: 0,
            suffix: ' · NSFW',
            countsOnly: true,
            onStrip: true,
          ),
        ),
      ),
    );
    final Text text = tester.widget<Text>(find.byType(Text));
    final List<TextSpan> spans = (text.textSpan! as TextSpan).children!
        .cast<TextSpan>();
    expect(spans.length, 2);
    expect(spans[0].text, '1 files · 0 subfolders');
    expect(spans[0].style?.color, accent);
    expect(spans[1].style?.color, Colors.white70);
  });
}
