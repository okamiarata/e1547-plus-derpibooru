import 'dart:async';

import 'package:e1547/shared/widget/animated_like_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

AnimatedLikeButton _button({
  bool isLiked = false,
  required Future<bool> Function(bool) onTap,
}) => AnimatedLikeButton(
  isLiked: isLiked,
  likeBuilder: (liked) => Icon(liked ? Icons.favorite : Icons.favorite_border),
  onTap: onTap,
);

void main() {
  testWidgets('§1378 tap settles on the returned state and animates', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_button(onTap: (liked) async => !liked)));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pump();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1378 unmount mid-tap then complete does not crash', (
    tester,
  ) async {
    final completer = Completer<bool>();
    await tester.pumpWidget(_app(_button(onTap: (_) => completer.future)));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pump();
    // Source switch / tile recycle / detail close mid-like.
    await tester.pumpWidget(_app(const SizedBox.shrink()));
    completer.complete(true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1378 prop change syncs without recreating ticker', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_button(onTap: (liked) async => liked)));
    await tester.pumpWidget(
      _app(_button(isLiked: true, onTap: (liked) async => liked)),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
