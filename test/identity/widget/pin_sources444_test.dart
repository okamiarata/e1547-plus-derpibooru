import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

void main() {
  setUpAll(initializeTestApp);
  late TestEnvironment env;
  setUp(() async => env = await TestEnvironment.start());
  tearDown(() => env.dispose());

  testWidgets('§444 pin updates open Sources sheet without closing', (
    tester,
  ) async {
    final IdentityClient identities = IdentityClient(database: env.sqlite);
    await tester.runAsync(() => identities.activate(env.client.identity.id));
    await tester.pumpWidget(
      env.app(
        Builder(
          builder: (context) =>
              Scaffold(body: IdentitySwitcherSheet(parentContext: context)),
        ),
        providers: [
          Provider<AppStorage>.value(value: env.client.storage),
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
          ChangeNotifierProvider<TraitsClient>.value(
            value: TraitsClient(database: env.sqlite),
          ),
        ],
      ),
    );
    await tester.runAsync(() async {
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();
    expect(find.text('Pinned'), findsNothing);
    expect(find.byIcon(Icons.push_pin_outlined), findsWidgets);

    await tester.tap(find.byIcon(Icons.push_pin_outlined).first);
    await tester.pump();

    expect(find.byType(IdentitySwitcherSheet), findsOneWidget);
    expect(find.text('Pinned'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin), findsOneWidget);

    await tester.tap(find.byIcon(Icons.push_pin));
    await tester.pump();
    expect(find.byType(IdentitySwitcherSheet), findsOneWidget);
    expect(find.text('Pinned'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
