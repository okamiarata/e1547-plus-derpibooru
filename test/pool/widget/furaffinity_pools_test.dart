import 'dart:async';

import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

/// FurAffinity Pools scan (Okami, 2026-12-09): detail-fetching
/// favorites at FurAffinity pacing can take minutes, so the scan
/// must pause with progress and Continue instead of spinning
/// forever, and failures must end in Try again.
void main() {
  Post favorite(int id) => samplePost(id: id);

  Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('scan pauses with pools found, Continue resumes', (tester) async {
    final Completer<Post> hanging = Completer<Post>();
    int detail2Calls = 0;
    await tester.pumpWidget(
      app(
        FurAffinityPoolsPage(
          scanBudget: const Duration(seconds: 2),
          favoritesLoader: (page, token) async =>
              page == 1 ? [favorite(1), favorite(2), favorite(3)] : const [],
          detailLoader: (id, token) async {
            if (id == 1) {
              return samplePost(
                relationships: const Relationships(
                  parentId: null,
                  hasChildren: true,
                  hasActiveChildren: true,
                  children: [2],
                ),
              ).copyWith(description: 'Pool title');
            }
            if (id == 2) {
              detail2Calls++;
              if (detail2Calls == 1) return hanging.future;
            }
            return samplePost(id: id);
          },
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();

    expect(find.text('Pool title'), findsOneWidget);
    expect(find.textContaining('Scan paused'), findsOneWidget);
    expect(find.text('Continue scanning'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    hanging.complete(samplePost(id: 2));
    await tester.tap(find.text('Continue scanning'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Scan complete'), findsOneWidget);
    expect(find.text('Pool title'), findsOneWidget);
  });

  testWidgets('favorites failure ends in Try again, then empty', (
    tester,
  ) async {
    int calls = 0;
    await tester.pumpWidget(
      app(
        FurAffinityPoolsPage(
          favoritesLoader: (page, token) async {
            calls++;
            if (calls == 1) throw UnsupportedError('boom');
            return const [];
          },
          detailLoader: (id, token) async => samplePost(id: id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Failed to load FurAffinity pools'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.textContaining('No multi-page pools found'), findsOneWidget);
    expect(find.textContaining('Scan complete'), findsOneWidget);
  });
}
