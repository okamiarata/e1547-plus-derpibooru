import 'dart:io';

import 'package:e1547/shared/data/nsfw_switch.dart';
import 'package:e1547/shared/widget/navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    resetFullscreenMenuHidden();
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
  });

  test('§880 count is derived from owners; reset clears them', () {
    final FullscreenMenuHide a = FullscreenMenuHide();
    final FullscreenMenuHide b = FullscreenMenuHide();
    a.set(true);
    b.set(true);
    expect(fullscreenMenuHiddenCount.value, 2);
    // Safety reset while owners still hold: no drift.
    resetFullscreenMenuHidden();
    expect(fullscreenMenuHiddenCount.value, 0);
    expect(a.held, isFalse);
    expect(b.held, isFalse);
    // Later releases cannot drive the count negative or
    // strand a hold; a fresh hold still counts once.
    a.release();
    b.set(true);
    expect(fullscreenMenuHiddenCount.value, 1);
    b.release();
    expect(fullscreenMenuHiddenCount.value, 0);
  });

  testWidgets('§880 safety hamburger restores the menu', (tester) async {
    // §933 supersedes: the rail stays in fullscreen, so
    // no safety duplicate ever activates; the button
    // itself still clears a stale hold if painted.
    final FullscreenMenuHide hold = FullscreenMenuHide()..set(true);
    expect(fullscreenMenuSafetyActive, isFalse);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: PreferredSize(
            preferredSize: Size.fromHeight(kToolbarHeight),
            child: ListenableBuilder(
              listenable: fullscreenMenuHiddenCount,
              builder: _safetyBar,
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.menu), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pump();
    expect(fullscreenMenuHiddenCount.value, 0);
    expect(hold.held, isFalse);
    expect(drawerExpandedSwitch.value, isTrue);
    expect(find.byIcon(Icons.menu), findsNothing);
  });

  test('§880 owners release on pop/cover/dispose; streaming wired', () {
    final String frame = File(
      'lib/post/widget/shared/frame.dart',
    ).readAsStringSync();
    expect(frame, contains('void didPop()'));
    expect(frame, contains('void didPushNext()'));
    expect(frame, contains('_syncMenuHidden(true)'));
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final int dispose = playlist.indexOf('class _PlaybackFullscreenPageState');
    final String page = playlist.substring(dispose, dispose + 3000);
    final String disposeBody = page.substring(page.indexOf('void dispose()'));
    expect(
      disposeBody.indexOf('_menuHide.release()'),
      lessThan(disposeBody.indexOf('addPostFrameCallback')),
    );
    final String streaming = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(
      'FullscreenMenuSafetyButton'.allMatches(streaming).length,
      greaterThanOrEqualTo(2),
    );
  });
}

Widget _safetyBar(BuildContext context, Widget? _) => AppBar(
  leading: fullscreenMenuHiddenCount.value > 0
      ? const FullscreenMenuSafetyButton()
      : null,
  title: const Text('Twitch'),
);
