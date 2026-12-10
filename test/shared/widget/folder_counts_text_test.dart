import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('folder counts take theme accent, title/NSFW do not', (
    tester,
  ) async {
    const Color accent = Color(0xFFAA0000);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: const ColorScheme.dark(primary: accent)),
        home: const Scaffold(
          body: FolderCountsText(
            title: 'Comic',
            fileCount: 3,
            subfolderCount: 2,
            suffix: ' · NSFW',
          ),
        ),
      ),
    );
    final Text text = tester.widget<Text>(find.byType(Text));
    final List<TextSpan> spans = (text.textSpan! as TextSpan).children!
        .cast<TextSpan>();
    expect(spans[0].text, 'Comic\n');
    expect(spans[0].style?.color, isNull);
    expect(spans[1].text, '3 files · 2 subfolders');
    expect(spans[1].style?.color, accent);
    expect(spans[2].text, ' · NSFW');
    expect(spans[2].style?.color, isNull);
  });
}
