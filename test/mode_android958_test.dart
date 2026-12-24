import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/widget/drawer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §958 (Okami 2026-12-24 10:41 CST, Android):
/// «En android tambien pasa lo de que no me deja salir
/// de streaming, se queda trabado en ese modo», menu
/// Kurosearch Streaming with mode icons. Log same
/// minute: uncaught «Bad state: Hidden Philomena
/// WebView was removed».
void main() {
  testWidgets('§958 Android finger tap leaves Streaming mode', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    settings.drawerMode.value = DrawerMode.streaming;
    final RouterDrawerController controller = RouterDrawerController(
      destinations: const [],
    );
    drawerExpandedSwitch.value = true;
    addTearDown(() => drawerExpandedSwitch.value = false);
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: settings,
        child: ChangeNotifierProvider<RouterDrawerController>.value(
          value: controller,
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.android),
            home: const Scaffold(body: DrawerModeSwitcher()),
          ),
        ),
      ),
    );
    await tester.pump();

    // Finger tap with jitter past the §949 mouse
    // tolerance on the Gallery variant button: the
    // variant sheet must open, not stay in Streaming.
    final Offset center = tester.getCenter(
      find.byTooltip('Gallery / Manga / Series'),
    );
    final TestGesture gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.touch,
    );
    await gesture.moveBy(const Offset(10, 8));
    await tester.pump(const Duration(milliseconds: 80));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Manga / Series'), findsWidgets);

    await tester.tap(find.text('Manga / Series').last);
    await tester.pumpAndSettle();
    expect(settings.drawerMode.value, DrawerMode.manga);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§958 touch activator tolerates finger jitter', (tester) async {
    int runs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PointerClickActivator(
              onActivate: () => runs++,
              child: const SizedBox(width: 80, height: 80),
            ),
          ),
        ),
      ),
    );
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byType(SizedBox).last),
      kind: PointerDeviceKind.touch,
    );
    await gesture.moveBy(const Offset(14, 10));
    await tester.pump(const Duration(milliseconds: 120));
    await gesture.up();
    await tester.pump();
    expect(runs, 1);
  });
}
