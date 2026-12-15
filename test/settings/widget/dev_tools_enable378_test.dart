import 'package:e1547/settings/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('§378 Enable Dev Tools off by default, hides section, persists', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'devTools.jsonGallerySpecs.v1': ['saved-spec'],
      'customHostsEnabled': true,
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final Settings settings = Settings(prefs);

    // Default off, and existing specs/sources untouched.
    expect(settings.devToolsEnabled.value, isFalse);
    expect(settings.customHostsEnabled.value, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [DevToolsSettings(settings: settings)]),
        ),
      ),
    );

    // Switch with the </> icon; tools hidden until enabled.
    expect(find.text('Enable Dev Tools'), findsOneWidget);
    expect(find.byIcon(Icons.code), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(find.text('Check a host or link'), findsNothing);
    expect(find.textContaining('Import source'), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(settings.devToolsEnabled.value, isTrue);
    expect(find.text('Check a host or link'), findsOneWidget);

    // Persisted across a fresh Settings over the same prefs.
    expect(Settings(prefs).devToolsEnabled.value, isTrue);
    expect(prefs.getBool('devToolsEnabled'), isTrue);

    // Turning it back off hides the section again without
    // deleting specs or disabling existing sources.
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Check a host or link'), findsNothing);
    expect(prefs.getStringList('devTools.jsonGallerySpecs.v1'), ['saved-spec']);
    expect(settings.customHostsEnabled.value, isTrue);
  });
}
