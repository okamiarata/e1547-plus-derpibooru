import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';
import '../_support/images.dart';

/// §475: Manage sources is an administrator page like
/// Gallery's Manage accounts — sources by category with
/// edit/remove, Add source, Gallery switches.
void main() {
  late TestEnvironment env;
  late IdentityClient identities;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    identities = IdentityClient(database: env.sqlite);
    final Identity tester = await identities.add(
      IdentityRequest(host: env.fake.url, username: 'tester'),
    );
    await identities.activate(tester.id);
    await StreamingSourcesRepository(database: env.sqlite).add(
      const StreamingSource(
        name: 'My Radio',
        kind: StreamingSourceKind.radio,
        baseUrl: 'https://radio.example.net/stream',
      ),
    );
  });

  tearDownAll(() async {
    identities.dispose();
    await env.dispose();
  });

  testWidgets('§475 admin lists, edits and removes sources', (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Client>.value(value: env.client),
          Provider<AppStorage>.value(value: env.client.storage),
          Provider<Settings>.value(value: env.settings),
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
          ChangeNotifierProvider<TraitsClient>.value(
            value: TraitsClient(database: env.sqlite),
          ),
          Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
        ],
        child: const MaterialApp(home: MultimediaSourcesAdminPage()),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();

    expect(find.text('Manage multimedia accounts'), findsOneWidget);
    expect(find.text('My Radio'), findsOneWidget);
    expect(find.text('Add multimedia account'), findsOneWidget);
    expect(find.text('Manage Gallery Accounts'), findsOneWidget);

    // Edit via the ⋮ menu, like Gallery accounts.
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit multimedia account'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'My Radio'),
      'Renamed Radio',
    );
    await tester.tap(find.text('Save'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.text('Renamed Radio'), findsOneWidget);

    // Remove via the ⋮ menu.
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove account'));
    for (int i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      if (find.text('Renamed Radio').evaluate().isEmpty) break;
    }
    expect(find.text('Renamed Radio'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
