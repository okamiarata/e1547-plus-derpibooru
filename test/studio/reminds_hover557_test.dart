import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §557: Reminds showed a plain icon row with no hover;
/// Okami: "Tasks hover bien, Reminds igual" — the same
/// StudioTaskCard (cover 16/9 on top, checkbox, title,
/// subtitle) in both.
void main() {
  setUpAll(initializeTestApp);
  StudioTask task({bool cover = true}) => StudioTask(
    id: 7,
    title: 'Entregar página',
    reminderAt: DateTime(2026, 12, 17, 9),
    cover: cover ? NoteImage.url('https://example.com/cover.jpg') : null,
  );

  displayTest('task card shows hover cover, checkbox, tap opens', (
    tester,
  ) async {
    int taps = 0;
    bool? toggled;
    final TestEnvironment env = await TestEnvironment.start();
    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: StudioTaskCard(
            task: task(),
            subtitle: 'Tomorrow • Notify me on',
            onTap: () => taps++,
            onToggle: (v) => toggled = v,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CoverImage), findsOneWidget);
    final Size cover = tester.getSize(find.byType(CoverImage));
    expect(cover.width / cover.height, closeTo(16 / 9, 0.01));
    expect(find.text('Entregar página'), findsOneWidget);
    expect(find.textContaining('Notify me on'), findsOneWidget);
    await tester.tap(find.byType(CoverImage));
    expect(taps, 1);
    await tester.tap(find.byType(Checkbox));
    expect(toggled, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => env.dispose().timeout(const Duration(seconds: 5), onTimeout: () {}),
    );
  });

  displayTest('task card without cover is just the row', (tester) async {
    final TestEnvironment env = await TestEnvironment.start();
    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: StudioTaskCard(
            task: task(cover: false),
            subtitle: 'Tomorrow',
            onTap: () {},
            onToggle: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CoverImage), findsNothing);
    expect(find.byType(Checkbox), findsOneWidget);
    expect(find.text('Entregar página'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => env.dispose().timeout(const Duration(seconds: 5), onTimeout: () {}),
    );
  });
}
