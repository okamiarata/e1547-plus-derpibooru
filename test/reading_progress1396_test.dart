import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingProgressEntry entry({int page = 22, bool finished = false}) =>
    ReadingProgressEntry(
      key: 'h|pool:1',
      host: 'h',
      title: 'Obra',
      pageId: page + 1,
      pageIndex: page,
      furthestIndex: page,
      total: 48,
      fraction: 0.45,
      finished: finished,
      updatedAt: DateTime(2027),
    );

void main() {
  test('§1396 reabrir en lectura regresa directo; terminado no', () {
    expect(readingAutoResume(entry()), isTrue);
    expect(readingAutoResume(entry(page: 0)), isFalse);
    expect(readingAutoResume(entry(finished: true)), isFalse);
    expect(readingAutoResume(null), isFalse);
  });

  test('§1396 página guardada sin cargar pide siguiente página', () {
    expect(readingResumeNeedsFetch(entry(page: 60), 48, true), isTrue);
    expect(readingResumeNeedsFetch(entry(page: 60), 48, false), isFalse);
    expect(readingResumeNeedsFetch(entry(page: 10), 48, true), isFalse);
  });

  testWidgets('§1396 barra usa fracción scroll, pastilla página/total', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReadingProgressOverlay(index: 22, total: 48, fraction: 0.9),
        ),
      ),
    );
    expect(find.text('pág. 23/48 · 48 %'), findsOneWidget);
    final LinearProgressIndicator bar = tester.widget(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.9);
  });
}
