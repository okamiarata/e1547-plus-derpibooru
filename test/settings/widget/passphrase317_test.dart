import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §317 (Okami 2026-12-13): the backup passphrase field also
/// appears in the Google Drive card — it was confusing to
/// type it in WebDAV when using Google. Both fields share
/// the exact same controller/state, and the passphrase is
/// never stored in preferences.
void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() => env.dispose());

  displayTest('passphrase field shared by WebDAV and Google cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      env.app(
        const Scaffold(body: SingleChildScrollView(child: WebDavSyncSection())),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await tester.pump();

    final Finder fields = find.widgetWithText(
      TextField,
      'Backup passphrase (not stored)',
    );
    expect(fields, findsNWidgets(2));
    expect(find.textContaining('not your Google password'), findsWidgets);

    TextEditingController controllerAt(int index) =>
        tester.widget<TextField>(fields.at(index)).controller!;
    expect(
      identical(controllerAt(0), controllerAt(1)),
      isTrue,
      reason: 'both cards share one controller',
    );

    // Type in the Google card field: WebDAV reflects it.
    await tester.ensureVisible(fields.at(1));
    await tester.pump();
    await tester.enterText(fields.at(1), 'correct horse');
    await tester.pump();
    expect(controllerAt(0).text, 'correct horse');
    expect(controllerAt(1).text, 'correct horse');

    // Clear in the WebDAV field: Google reflects it.
    await tester.ensureVisible(fields.at(0));
    await tester.pump();
    await tester.enterText(fields.at(0), '');
    await tester.pump();
    expect(controllerAt(1).text, isEmpty);

    // Never persisted: no preference holds the passphrase.
    await tester.enterText(fields.at(0), 'correct horse');
    await tester.pump();
    final SharedPreferences preferences = storage.preferences;
    for (final String key in preferences.getKeys()) {
      expect(
        '${preferences.get(key)}',
        isNot(contains('correct horse')),
        reason: 'passphrase must not be stored under $key',
      );
    }
  });
}
