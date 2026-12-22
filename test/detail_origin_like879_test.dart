// §879 (Okami 2026-12-21 18:01 CST): «El boton de
// like no esta dentro del video, solo en las
// listas» (Bilibili detail, §877).
import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('origin heart shows inside synthetic detail and writes', (
    tester,
  ) async {
    final ValueNotifier<bool> liked = ValueNotifier<bool>(false);
    final List<bool> writes = [];
    await tester.pumpWidget(
      MaterialApp(
        home: MultimediaDetailScope(
          synthetic: true,
          originLiked: liked,
          onToggleOriginLike: (value) async => writes.add(value),
          child: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  Text(canShowFavoriteButton(context) ? 'show' : 'hide'),
                  const OriginLikeButton(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('show'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pump();
    expect(writes, [true]);
    expect(liked.value, isTrue);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
  });

  testWidgets('refused origin write reverts and shows error', (tester) async {
    final ValueNotifier<bool> liked = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      MaterialApp(
        home: MultimediaDetailScope(
          synthetic: true,
          originLiked: liked,
          onToggleOriginLike: (_) async =>
              throw StateError('Bilibili refused the favourite (code 65006).'),
          child: const Scaffold(body: OriginLikeButton()),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.favorite));
    await tester.pump();
    expect(liked.value, isTrue);
    expect(find.textContaining('65006'), findsOneWidget);
  });

  testWidgets('synthetic without origin like keeps no heart', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MultimediaDetailScope(
          synthetic: true,
          child: Scaffold(body: OriginLikeButton()),
        ),
      ),
    );
    expect(find.byIcon(Icons.favorite), findsNothing);
    expect(find.byIcon(Icons.favorite_border), findsNothing);
  });

  test('wiring: openPlaylistItem travels the origin like', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('onToggleOriginLike: originLike'));
    expect(playlist, contains('originLiked: originLiked'));
    final String fab = File(
      'lib/post/widget/detail/widget/fab.dart',
    ).readAsStringSync();
    expect(fab, contains('onToggleOriginLikeOf(context)'));
  });
}
