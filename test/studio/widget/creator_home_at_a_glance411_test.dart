import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §411: Creator Home "At a glance" is one single row at phone
/// width — all cards visible side by side, including the fifth
/// Artist Requests card when outgoing requests exist. Never a
/// Wrap second row, never hidden behind horizontal scrolling.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = StudioRepository(database: env.sqlite);

    // One outgoing artist request, so the fifth card is present
    // (and the Home is non-empty). No agreed date: not overdue,
    // so no Urgent section joins in.
    await repository.insertArtistRequest(
      ArtistRequest(artistContactId: 1, description: 'Glance request'),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('at a glance cards share one row at phone width', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CreatorHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);

    expect(tester.takeException(), isNull);
    expect(find.text('At a glance'), findsOneWidget);

    const List<String> labels = [
      'Open Requests',
      'Open Projects',
      'Finished',
      'References',
      'Artist Requests',
    ];
    final List<Rect> cardRects = [
      for (final String label in labels)
        tester.getRect(
          find.ancestor(of: find.text(label), matching: find.byType(Card)),
        ),
    ];

    // Same row: every card top (and label) at the same Y.
    for (int i = 1; i < labels.length; i++) {
      expect(
        cardRects[i].top,
        closeTo(cardRects[0].top, 0.5),
        reason: '${labels[i]} card is not on the first row',
      );
      expect(
        tester.getTopLeft(find.text(labels[i])).dy,
        closeTo(tester.getTopLeft(find.text(labels[0])).dy, 0.5),
        reason: '${labels[i]} label is not on the first row',
      );
      // Left to right, no overlap.
      expect(cardRects[i].left, greaterThanOrEqualTo(cardRects[i - 1].right));
    }

    // All fully visible inside the 360-wide phone viewport:
    // nothing pushed off-screen or into a scrollable overflow.
    for (int i = 0; i < labels.length; i++) {
      expect(cardRects[i].left, greaterThanOrEqualTo(0), reason: labels[i]);
      expect(cardRects[i].right, lessThanOrEqualTo(360), reason: labels[i]);
      expect(cardRects[i].width, greaterThan(0), reason: labels[i]);
    }
  });
}
