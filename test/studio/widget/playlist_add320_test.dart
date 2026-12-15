import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §320 (Okami 2026-12-13): Playlist gets one + instead of
/// separate file/link buttons; it offers File / URL / Post /
/// Radio (§368).
void main() {
  manual408();
  testWidgets('add selector offers File, URL, Post and Radio', (tester) async {
    String? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaylistAddMenuSheet(
            onFile: () => choice = 'file',
            onUrl: () => choice = 'url',
            onPost: () => choice = 'post',
            onRadio: () => choice = 'radio',
            onStreaming: () => choice = 'streaming',
          ),
        ),
      ),
    );
    expect(find.text('File'), findsOneWidget);
    expect(find.text('URL'), findsOneWidget);
    expect(find.text('Post'), findsOneWidget);
    expect(find.text('Radio'), findsOneWidget);
    expect(find.text('Streaming'), findsOneWidget);
    await tester.tap(find.text('Post'));
    expect(choice, 'post');
    await tester.tap(find.text('File'));
    expect(choice, 'file');
    await tester.tap(find.text('URL'));
    expect(choice, 'url');
    await tester.tap(find.text('Radio'));
    expect(choice, 'radio');
    await tester.tap(find.text('Streaming'));
    expect(choice, 'streaming');
  });
}

void manual408() {
  testWidgets('§408 Multimedia add is Add manually + Post', (tester) async {
    String? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaylistAddMenuSheet(
            onFile: () => choice = 'file',
            onUrl: () => choice = 'url',
            onPost: () => choice = 'post',
            onRadio: () => choice = 'radio',
            onStreaming: () => choice = 'streaming',
            onManual: () => choice = 'manual',
          ),
        ),
      ),
    );
    expect(find.text('Add manually'), findsOneWidget);
    expect(find.text('Post'), findsOneWidget);
    expect(find.text('File'), findsNothing);
    expect(find.text('URL'), findsNothing);
    await tester.tap(find.text('Add manually'));
    expect(choice, 'manual');
  });
}
