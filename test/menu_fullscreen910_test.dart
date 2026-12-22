import 'dart:io';

import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/post/widget/shared/frame.dart';
import 'package:e1547/shared/data/nsfw_switch.dart';
import 'package:e1547/shared/widget/dismiss.dart';
import 'package:e1547/shared/widget/navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Widget _app(AnyRouteObserver observer, Widget home) =>
    Provider<AnyRouteObserver>.value(
      value: observer,
      child: MaterialApp(navigatorObservers: [observer], home: home),
    );

Widget _fullscreenPage() => ScaffoldFrame(
  child: ScaffoldFrameSystemUI(
    child: Builder(
      builder: (context) => Scaffold(
        body: Column(
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('uncover'),
                    ),
                  ),
                ),
              ),
              child: const Text('cover'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('exit'),
            ),
          ],
        ),
      ),
    ),
  ),
);

Widget _home(void Function(BuildContext) open) => Builder(
  builder: (context) => Scaffold(
    body: TextButton(onPressed: () => open(context), child: const Text('open')),
  ),
);

void main() {
  setUp(() {
    resetFullscreenMenuHidden();
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
  });

  testWidgets('§910 fullscreen hold releases covered, reapplies, exits clean', (
    tester,
  ) async {
    final observer = AnyRouteObserver();
    await tester.pumpWidget(
      _app(
        observer,
        _home(
          (context) => Navigator.of(
            context,
          ).push(DismissRoute<void>(builder: (_) => _fullscreenPage())),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Frame starts hidden: immersive hold is on.
    expect(fullscreenMenuHiddenCount.value, 1);
    // Another route on top gets its menu back.
    await tester.tap(find.text('cover'));
    await tester.pumpAndSettle();
    expect(fullscreenMenuHiddenCount.value, 0);
    // Back on the fullscreen page, frame still hidden.
    await tester.tap(find.text('uncover'));
    await tester.pumpAndSettle();
    expect(fullscreenMenuHiddenCount.value, 1);
    // Leaving fullscreen restores the collapsed menu.
    await tester.tap(find.text('exit'));
    await tester.pumpAndSettle();
    expect(fullscreenMenuHiddenCount.value, 0);
  });

  testWidgets('§910 split secondary fullscreen never hides primary menu', (
    tester,
  ) async {
    final observer = AnyRouteObserver();
    await tester.pumpWidget(
      DrawerModeScope(
        mode: DrawerMode.viewer,
        onModeChanged: (_) {},
        isSecondaryPanel: true,
        child: _app(
          observer,
          _home(
            (context) => Navigator.of(
              context,
            ).push(DismissRoute<void>(builder: (_) => _fullscreenPage())),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(fullscreenMenuHiddenCount.value, 0);
    await tester.tap(find.text('exit'));
    await tester.pumpAndSettle();
    expect(fullscreenMenuHiddenCount.value, 0);
  });

  testWidgets('§910 workspace tab fullscreen still hides its own menu', (
    tester,
  ) async {
    final observer = AnyRouteObserver();
    await tester.pumpWidget(
      DrawerModeScope(
        mode: DrawerMode.viewer,
        onModeChanged: (_) {},
        isSecondaryPanel: true,
        hasInlineMenu: true,
        child: _app(
          observer,
          _home(
            (context) => Navigator.of(
              context,
            ).push(DismissRoute<void>(builder: (_) => _fullscreenPage())),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(fullscreenMenuHiddenCount.value, 1);
    await tester.tap(find.text('exit'));
    await tester.pumpAndSettle();
    expect(fullscreenMenuHiddenCount.value, 0);
  });

  test('§910 playback fullscreen owner is route-aware; tab switch clears', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final int start = playlist.indexOf('class _PlaybackFullscreenPageState');
    final String page = playlist.substring(start, start + 4000);
    expect(page, contains('with DefaultRouteAware<_PlaybackFullscreenPage>'));
    expect(page, contains('void didPushNext()'));
    expect(page, contains('void didPopNext()'));
    expect(page, contains('void didPop()'));
    expect(page, contains('if (_covered || !_hideApplies) return;'));
    final String tabs = File(
      'lib/app/widget/workspace_tabs.dart',
    ).readAsStringSync();
    final int activeChange = tabs.indexOf('if (active != _lastActiveTab)');
    expect(
      tabs.substring(activeChange, activeChange + 1200),
      contains('resetFullscreenMenuHidden();'),
    );
  });
}
