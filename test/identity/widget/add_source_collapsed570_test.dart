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

  // §570: Add source opened from the collapsed menu did
  // nothing (the source button worked). Opening the
  // Sources sheet rolls the unrolled menu back to the
  // rail, unmounting the header context that opened it;
  // navigating through that defunct context closed the
  // sheet silently. The sheet must navigate through its
  // own Navigator instead.
  testWidgets('§570 Add source works after opener unmounts', (tester) async {
    final IdentityClient identities = IdentityClient(database: env.sqlite);
    await tester.runAsync(() => identities.activate(env.client.identity.id));
    final ValueNotifier<bool> showHeader = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: showHeader,
            builder: (context, show, _) => show
                ? Builder(
                    builder: (headerContext) => TextButton(
                      onPressed: () {
                        showIdentitySwitcherSheet(headerContext);
                        // The menu rolls back to the rail:
                        // the header unmounts.
                        showHeader.value = false;
                      },
                      child: const Text('open sources'),
                    ),
                  )
                : const Text('rail'),
          ),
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
    await tester.tap(find.text('open sources'));
    await tester.pumpAndSettle();
    expect(find.text('rail'), findsOneWidget);
    expect(find.byType(IdentitySwitcherSheet), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Add source'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add source'));
    await tester.pumpAndSettle();

    // The Add source selector opened, with its presets.
    expect(find.text('Add source'), findsOneWidget);
    expect(find.text('e621'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
