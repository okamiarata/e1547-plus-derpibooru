import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ReadingProgressStore.resetCacheForTest();
  });

  test('§1085 record keeps last + furthest, finished sticks', () async {
    await ReadingProgressStore.record(
      key: 'h|pool:1',
      host: 'h',
      title: 'Obra',
      pageId: 23,
      pageIndex: 22,
      total: 48,
    );
    ReadingProgressEntry? entry = await ReadingProgressStore.get('h|pool:1');
    expect(entry?.label, 'pág. 23/48 · 48 %');
    expect(entry?.finished, isFalse);

    // Releer desde antes no retrocede el punto más lejos.
    await ReadingProgressStore.record(
      key: 'h|pool:1',
      host: 'h',
      title: 'Obra',
      pageId: 5,
      pageIndex: 4,
      total: 48,
    );
    entry = await ReadingProgressStore.get('h|pool:1');
    expect(entry?.pageIndex, 4);
    expect(entry?.furthestIndex, 22);

    await ReadingProgressStore.record(
      key: 'h|pool:1',
      host: 'h',
      title: 'Obra',
      pageId: 48,
      pageIndex: 47,
      total: 48,
    );
    entry = await ReadingProgressStore.get('h|pool:1');
    expect(entry?.finished, isTrue);
    await ReadingProgressStore.record(
      key: 'h|pool:1',
      host: 'h',
      title: 'Obra',
      pageId: 1,
      pageIndex: 0,
      total: 48,
    );
    entry = await ReadingProgressStore.get('h|pool:1');
    expect(entry?.finished, isTrue, reason: 'releer no destermina');
  });

  test('§1085 prohibited never records; remove/clear work', () async {
    final ReadingProgressEntry? blocked = await ReadingProgressStore.record(
      key: 'h|pool:2',
      host: 'h',
      title: 'X',
      pageId: 1,
      pageIndex: 0,
      total: 10,
      prohibited: true,
    );
    expect(blocked, isNull);
    expect(await ReadingProgressStore.load(), isEmpty);

    await ReadingProgressStore.record(
      key: 'h|pool:3',
      host: 'h',
      title: 'Y',
      pageId: 1,
      pageIndex: 0,
      total: 10,
    );
    await ReadingProgressStore.remove('h|pool:3');
    expect(await ReadingProgressStore.load(), isEmpty);
  });

  test('§1085 resume by page id, nearest when gone', () {
    final ReadingProgressEntry entry = ReadingProgressEntry(
      key: 'k',
      host: 'h',
      title: 'T',
      pageId: 30,
      pageIndex: 2,
      furthestIndex: 2,
      total: 5,
      updatedAt: DateTime(2026),
    );
    expect(readingResumeIndex(entry, [10, 20, 25, 30, 40]), 3);
    expect(readingResumeIndex(entry, [10, 20]), 1);
  });

  testWidgets('§1085 overlay shows pill and bar', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ReadingProgressOverlay(index: 22, total: 48)),
      ),
    );
    expect(find.text('pág. 23/48 · 48 %'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });
}
