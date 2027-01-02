import 'dart:async';
import 'dart:io';

import 'package:e1547/shared/widget/animated_like_button.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// §1438: FavoriteButton AnimationController.stop null
// check + Linpx search 428 x3 (Android build §1407–§1432).
void main() {
  test('no explicit AnimationController/ticker in like button', () {
    final String src = File(
      'lib/shared/widget/animated_like_button.dart',
    ).readAsStringSync();
    expect(src, isNot(contains('AnimationController(')));
    expect(src, isNot(contains('SingleTickerProviderStateMixin')));
    expect(src, contains('TweenAnimationBuilder'));
  });

  testWidgets('prop flip during pending tap does not crash', (tester) async {
    final completer = Completer<bool>();
    Widget app(bool liked) => MaterialApp(
      home: Scaffold(
        body: AnimatedLikeButton(
          isLiked: liked,
          likeBuilder: (l) => Icon(l ? Icons.favorite : Icons.favorite_border),
          onTap: (_) => completer.future,
        ),
      ),
    );
    await tester.pumpWidget(app(false));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pump();
    // Mutation rebuild flips isLiked mid-tap (§1438 stack).
    await tester.pumpWidget(app(true));
    await tester.pump(const Duration(milliseconds: 100));
    completer.complete(true);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('linpx search 428 hidden leg, token stays in page', () {
    final String src = File('lib/studio/data/fanfic.dart').readAsStringSync();
    expect(src, contains('leg=search outcome=ok variant=hidden'));
    final String script = linpxHiddenSearchScript('a b', 2);
    expect(script, contains('x-linpx-token'));
    expect(script, contains('search/novel/a%20b/cache?page=2'));
    expect(script, isNot(contains('token:')));
  });

  test('linpx search page parse filters prohibited', () {
    final page = linpxSearchPageFromJson({
      'total': 2,
      'novels': [
        {
          'id': '1',
          'title': 'T',
          'userName': 'A',
          'tags': ['furry'],
        },
        {
          'id': '2',
          'title': 'X',
          'userName': 'B',
          'tags': ['lolicon', 'R-18'],
        },
      ],
    });
    expect(page.total, 2);
    expect(page.results.length, 1);
    expect(page.results.single.externalId, '1');
  });
}
