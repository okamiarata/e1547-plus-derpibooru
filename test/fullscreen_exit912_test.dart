import 'dart:io';

import 'package:e1547/post/widget/shared/frame.dart';
import 'package:e1547/shared/widget/navigation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// §912 (Okami 2026-12-22 00:52 CST probando §901
/// desktop, HentaiLa ya integrado): «al ponerlo en
/// pantall completa no hay boton para salir de
/// pantalla completa, ni usando esc. Si sirve usar
/// el scroll». Causes in code: the fullscreen
/// frame/bar start hidden (immersive §453) and only
/// a tap brought them back — no MouseRegion/hover
/// reveal existed anywhere in the player, so moving
/// the mouse painted no exit button; and Esc lived
/// only in the shell WindowShortcuts, popping the
/// ROOT navigator and needing a focused descendant,
/// so a fullscreen page in a workspace tab / split
/// panel (own navigator) or with focus lost to the
/// hidden frame never heard it. The media viewer's
/// bare embed fullscreen had no exit at all.
void main() {
  testWidgets('§912 Esc exits the fullscreen page own navigator', (
    tester,
  ) async {
    // Inner navigator = workspace tab / split panel;
    // the root navigator keeps its only route, which
    // is exactly what the shell Esc used to pop.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const FullscreenExitScope(
                        child: Scaffold(body: Text('fullscreen')),
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('fullscreen'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('fullscreen'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('§912 mouse move and wheel reveal the controls', (tester) async {
    int reveals = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FullscreenExitScope(
          onReveal: () => reveals++,
          child: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(120, 120));
    await tester.pump();
    expect(reveals, greaterThan(0));
    final int afterHover = reveals;
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(120, 120),
        scrollDelta: Offset(0, 40),
      ),
    );
    await tester.pump();
    expect(reveals, greaterThan(afterHover));
    await mouse.removePointer();
  });

  testWidgets('§912 hover reveal shows the hidden frame again', (tester) async {
    // The PostFullscreenFrame wiring: frame starts
    // hidden, hover shows it (app-bar back + bar),
    // auto-hide reschedules while playing.
    final ScaffoldFrameController controller = ScaffoldFrameController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScaffoldFrame(
          controller: controller,
          child: FullscreenExitScope(
            onReveal: () {
              controller.showFrame();
              controller.hideFrame(duration: const Duration(seconds: 3));
            },
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      ),
    );
    expect(controller.visible, isFalse);
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(200, 200));
    await tester.pump();
    expect(controller.visible, isTrue);
    await tester.pump(const Duration(seconds: 4));
    expect(controller.visible, isFalse);
    await mouse.removePointer();
  });

  testWidgets('§912 bare fullscreen paints its exit button', (tester) async {
    bool exited = false;
    await tester.pumpWidget(
      MaterialApp(
        home: FullscreenExitScope(
          showExitButton: true,
          onExit: () => exited = true,
          child: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
    await tester.tap(find.byIcon(Icons.fullscreen_exit));
    await tester.pump();
    expect(exited, isTrue);
  });

  test('§912 every fullscreen surface shares the exit scope', () {
    final String frame = File(
      'lib/post/widget/fullscreen/frame.dart',
    ).readAsStringSync();
    expect(frame, contains('FullscreenExitScope('));
    expect(frame, contains('controller.showFrame()'));
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    // Native and embed variants of the bar fullscreen.
    expect('FullscreenExitScope('.allMatches(playlist).length, 2);
    expect(playlist, contains('onExit: _minimize'));
    final String viewer = File(
      'lib/studio/widget/media_viewer.dart',
    ).readAsStringSync();
    expect(viewer, contains('showExitButton: true'));
    // Shell Esc leaves window fullscreen before
    // navigating back; fullscreen pages win first
    // through innermost focus.
    final String window = File('lib/app/widget/window.dart').readAsStringSync();
    expect(window, contains('manager.isFullScreen()'));
    expect(window, contains('manager.setFullScreen(false)'));
    // One fullscreen only (§834): the native surface
    // still carries no media_kit controls of its own.
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('controls: widget.controls'));
  });
}
