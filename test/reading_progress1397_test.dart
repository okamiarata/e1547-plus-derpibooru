import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

ReadingProgressEntry entry({
  int furthest = 23,
  int total = 48,
  bool finished = false,
}) => ReadingProgressEntry(
  key: 'h|pool:1',
  host: 'h',
  title: 'Obra',
  pageId: furthest + 1,
  pageIndex: furthest,
  furthestIndex: furthest,
  total: total,
  finished: finished,
  updatedAt: DateTime(2027),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§1397 portada: sin empezar no hay barra; empezado sí', () {
    expect(readingCoverProgress(null, 48), isNull);
    expect(readingCoverProgress(entry(furthest: 0), 48), isNull);
    expect(readingCoverProgress(entry(), 48), closeTo(24 / 48, 1e-9));
    expect(readingCoverProgress(entry(), 0), isNull);
  });

  test('§1397 páginas nuevas bajan la barra y desterminan', () {
    final ReadingProgressEntry done = entry(furthest: 47, finished: true);
    expect(readingCoverProgress(done, 48), 1.0);
    expect(done.finishedFor(48), isTrue);
    // El pool creció a 65: 48/65 y ya no está terminado.
    expect(readingCoverProgress(done, 65), closeTo(48 / 65, 1e-9));
    expect(done.finishedFor(65), isFalse);
    // Páginas quitadas: se acota a 1, nunca pasa.
    expect(readingCoverProgress(done, 30), 1.0);
  });

  test('§1397 refreshTotal actualiza marca sin mover página', () async {
    SharedPreferences.setMockInitialValues({});
    ReadingProgressStore.resetCacheForTest();
    await ReadingProgressStore.record(
      key: 'h|pool:1',
      host: 'h',
      title: 'Obra',
      pageId: 48,
      pageIndex: 47,
      total: 48,
    );
    expect((await ReadingProgressStore.get('h|pool:1'))!.finished, isTrue);
    await ReadingProgressStore.refreshTotal('h|pool:1', 65);
    final ReadingProgressEntry? after = await ReadingProgressStore.get(
      'h|pool:1',
    );
    expect(after!.total, 65);
    expect(after.finished, isFalse);
    expect(after.pageIndex, 47);
    expect(after.percent, closeTo(48 / 65, 1e-9));
  });

  testWidgets('§1397 barra de portada pinta solo empezados', (tester) async {
    SharedPreferences.setMockInitialValues({});
    ReadingProgressStore.resetCacheForTest();
    await ReadingProgressStore.record(
      key: 'h|pool:1',
      host: 'h',
      title: 'Obra',
      pageId: 24,
      pageIndex: 23,
      total: 48,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ReadingProgressCoverBar(
                progressKey: 'h|pool:1',
                currentTotal: 65,
              ),
              ReadingProgressCoverBar(
                progressKey: 'h|pool:2',
                currentTotal: 65,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final Finder bars = find.byType(LinearProgressIndicator);
    expect(bars, findsOneWidget);
    expect(
      tester.widget<LinearProgressIndicator>(bars).value,
      closeTo(24 / 65, 1e-9),
    );
  });
}
